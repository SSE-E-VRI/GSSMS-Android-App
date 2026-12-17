import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/core/database/local_cache_service.dart';
import 'package:gssms_mobile/core/push/push_device_api.dart';
import 'package:gssms_mobile/core/push/push_messaging.dart';
import 'package:gssms_mobile/core/push/push_registration_controller.dart';
import 'package:gssms_mobile/core/sync/sync_manager.dart';
import 'package:gssms_mobile/features/auth/data/auth_repository.dart';
import 'package:gssms_mobile/features/auth/domain/models/user_session.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/camc_breakdowns/camc_test_support.dart';

class MockAuthRepository extends Mock implements IAuthRepository {}

class FakePushMessaging implements PushMessaging {
  FakePushMessaging(this.order, {this.token = 'tok-1'});
  final List<String> order;
  String? token;
  int permissionCalls = 0;
  int getTokenCalls = 0;
  bool deleteThrows = false;
  final refresh = StreamController<String>.broadcast();

  @override
  Future<void> init() async {}
  @override
  Future<bool> requestPermission() async {
    permissionCalls++;
    return true;
  }

  @override
  Future<String?> getToken() async {
    getTokenCalls++;
    return token;
  }

  @override
  Stream<String> get onTokenRefresh => refresh.stream;
  @override
  Stream<PushTap> get onForegroundMessage => const Stream<PushTap>.empty();
  @override
  Stream<PushTap> get onOpenedApp => const Stream<PushTap>.empty();
  @override
  Future<PushTap?> getInitialTap() async => null;
  @override
  Future<void> deleteToken() async {
    order.add('deleteToken');
    if (deleteThrows) throw StateError('boom');
  }
}

class RecordingAdapter implements HttpClientAdapter {
  RecordingAdapter(this.order);
  final List<String> order;
  final List<RequestOptions> requests = [];
  bool unregisterThrows = false;
  bool unregisterHangs = false;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    final kind = options.path.contains('unregister') ? 'unregister' : 'register';
    order.add(kind);
    if (kind == 'unregister') {
      if (unregisterHangs) await Completer<void>().future;
      if (unregisterThrows) throw StateError('network down');
    }
    return ResponseBody.fromString(jsonEncode({}), 204);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late List<String> order;
  late FakePushMessaging push;
  late RecordingAdapter adapter;
  late MockAuthRepository repo;
  late ProviderContainer container;

  UserSession session({
    bool contract = true,
    bool offline = false,
    bool mustChange = false,
  }) =>
      camcSession(contract: contract)
          .copyWith(isOffline: offline, mustChangePassword: mustChange);

  ProviderContainer build({PushMessaging? messaging}) {
    final c = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(repo),
      localCacheServiceProvider.overrideWithValue(InMemoryLocalCacheService()),
      pushMessagingProvider.overrideWithValue(messaging ?? push),
      pushDeviceApiProvider.overrideWithValue(PushDeviceApi(dioWith(
          ScriptedAdapter((_) => (status: 204, body: {})))
        ..httpClientAdapter = adapter)),
      pushSignOutTimeoutProvider
          .overrideWithValue(const Duration(milliseconds: 50)),
    ]);
    c.listen(authControllerProvider, (p, n) {
      c.read(pushRegistrationProvider.notifier).onAuthChanged(p, n);
    });
    return c;
  }

  Future<void> login(UserSession s) async {
    when(() => repo.login(username: 'u', password: 'p'))
        .thenAnswer((_) async => s);
    await container.read(authControllerProvider.notifier).login('u', 'p');
    await pumpEventQueue();
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    order = [];
    push = FakePushMessaging(order);
    adapter = RecordingAdapter(order);
    repo = MockAuthRepository();
    when(() => repo.logout()).thenAnswer((_) async => order.add('repoLogout'));
    container = build();
  });

  tearDown(() => container.dispose());

  test('not configured (Noop) makes no HTTP call', () async {
    container.dispose();
    container = build(messaging: const NoopPushMessaging());
    await login(session());
    expect(adapter.requests, isEmpty);
  });

  test('contract staff online login registers with correct body', () async {
    await login(session());
    expect(adapter.requests, hasLength(1));
    expect(adapter.requests.single.path,
        '/api/v1/notifications/devices/register/');
    expect(adapter.requests.single.data, {'token': 'tok-1', 'platform': 'ANDROID'});
    expect(container.read(pushRegistrationProvider), isTrue);
  });

  for (final c in {
    'departmental': session(contract: false),
    'offline': session(offline: true),
    'must-change-password': session(mustChange: true),
  }.entries) {
    test('${c.key} session never touches push', () async {
      await login(c.value);
      expect(push.getTokenCalls, 0);
      expect(push.permissionCalls, 0);
      expect(adapter.requests, isEmpty);
    });
  }

  test('permission is asked only once per install but token still fetched',
      () async {
    await login(session());
    expect(push.permissionCalls, 1);
    container.dispose();
    container = build();
    await login(session());
    expect(push.permissionCalls, 1);
    expect(push.getTokenCalls, 2);
    expect(adapter.requests, hasLength(2));
  });

  test('token refresh re-registers', () async {
    await login(session());
    push.refresh.add('tok-2');
    await pumpEventQueue();
    expect(adapter.requests, hasLength(2));
    expect(adapter.requests.last.data, {'token': 'tok-2', 'platform': 'ANDROID'});
  });

  test('logout order: unregister, deleteToken, repository logout', () async {
    await login(session());
    order.clear();
    await container.read(authControllerProvider.notifier).logout();
    expect(order, ['unregister', 'deleteToken', 'repoLogout']);
    expect(adapter.requests.last.data, {'token': 'tok-1'});
    // No re-registration on refresh after sign-out.
    push.refresh.add('tok-3');
    await pumpEventQueue();
    expect(order, hasLength(3));
  });

  test('logout completes when unregister throws', () async {
    await login(session());
    adapter.unregisterThrows = true;
    order.clear();
    await container.read(authControllerProvider.notifier).logout();
    expect(order, ['unregister', 'deleteToken', 'repoLogout']);
  });

  test('logout completes when unregister hangs past the timeout', () async {
    await login(session());
    adapter.unregisterHangs = true;
    order.clear();
    await container.read(authControllerProvider.notifier).logout();
    expect(order, ['unregister', 'deleteToken', 'repoLogout']);
  });

  test('logout completes when deleteToken throws', () async {
    await login(session());
    push.deleteThrows = true;
    order.clear();
    await container.read(authControllerProvider.notifier).logout();
    expect(order, ['unregister', 'deleteToken', 'repoLogout']);
  });

  test('session expiry only deletes the token (no HTTP)', () async {
    await login(session());
    order.clear();
    await container.read(authControllerProvider.notifier).handleSessionExpired();
    expect(order, ['deleteToken']);
  });
}
