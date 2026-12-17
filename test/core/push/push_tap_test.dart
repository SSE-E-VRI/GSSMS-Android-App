import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/core/database/local_cache_service.dart';
import 'package:gssms_mobile/core/network/dio_client.dart';
import 'package:gssms_mobile/core/push/push_messaging.dart';
import 'package:gssms_mobile/core/push/push_navigation.dart';
import 'package:gssms_mobile/core/push/push_tap_coordinator.dart';
import 'package:gssms_mobile/core/sync/sync_manager.dart';
import 'package:gssms_mobile/features/auth/domain/models/user_session.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:gssms_mobile/features/camc_breakdowns/presentation/controllers/camc_breakdown_controllers.dart';
import 'package:gssms_mobile/features/camc_breakdowns/presentation/screens/camc_breakdown_by_id_screen.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/camc_breakdowns/camc_test_support.dart';
import 'push_registration_test.dart' show MockAuthRepository;

class TapPushMessaging implements PushMessaging {
  PushTap? initial;
  final opened = StreamController<PushTap>.broadcast();
  final foreground = StreamController<PushTap>.broadcast();

  @override
  Future<void> init() async {}
  @override
  Future<bool> requestPermission() async => false;
  @override
  Future<String?> getToken() async => null;
  @override
  Stream<String> get onTokenRefresh => const Stream<String>.empty();
  @override
  Stream<PushTap> get onForegroundMessage => foreground.stream;
  @override
  Stream<PushTap> get onOpenedApp => opened.stream;
  @override
  Future<PushTap?> getInitialTap() async => initial;
  @override
  Future<void> deleteToken() async {}
}

class _Host extends StatefulWidget {
  const _Host(this.nav, this.messenger);
  final GlobalKey<NavigatorState> nav;
  final GlobalKey<ScaffoldMessengerState> messenger;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  PushTapCoordinator? c;

  @override
  void initState() {
    super.initState();
    c = PushTapCoordinator(
      container: ProviderScope.containerOf(context, listen: false),
      navigatorKey: widget.nav,
      messengerKey: widget.messenger,
    )..start();
  }

  @override
  void dispose() {
    c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        navigatorKey: widget.nav,
        scaffoldMessengerKey: widget.messenger,
        home: const Scaffold(body: Text('home')),
      );
}

void main() {
  late TapPushMessaging push;
  late MockAuthRepository repo;
  late ScriptedAdapter adapter;
  late GlobalKey<NavigatorState> nav;
  late GlobalKey<ScaffoldMessengerState> messenger;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    push = TapPushMessaging();
    repo = MockAuthRepository();
    when(() => repo.logout()).thenAnswer((_) async {});
    adapter = ScriptedAdapter((o) => o.path.endsWith('/7/')
        ? (status: 200, body: camcJson(id: 7))
        : o.path.endsWith('/99/')
            ? (status: 404, body: {'code': 'CAMC_BREAKDOWN_NOT_FOUND'})
            : (status: 200, body: [camcJson(id: 7)]));
    nav = GlobalKey<NavigatorState>();
    messenger = GlobalKey<ScaffoldMessengerState>();
  });

  Future<ProviderContainer> pump(WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(repo),
        localCacheServiceProvider
            .overrideWithValue(InMemoryLocalCacheService()),
        pushMessagingProvider.overrideWithValue(push),
        authenticatedDioProvider.overrideWithValue(dioWith(adapter)),
      ],
      child: _Host(nav, messenger),
    ));
    await tester.pump();
    return ProviderScope.containerOf(tester.element(find.byType(_Host)));
  }

  Future<void> login(
      WidgetTester tester, ProviderContainer c, UserSession s) async {
    when(() => repo.login(username: 'u', password: 'p'))
        .thenAnswer((_) async => s);
    await c.read(authControllerProvider.notifier).login('u', 'p');
    await tester.pump();
    await tester.pump();
  }

  testWidgets('cold-start tap before auth navigates after contract login',
      (tester) async {
    push.initial = const PushTap(7);
    final c = await pump(tester);
    expect(c.read(pendingPushTargetProvider), 7);
    expect(find.text('CAMC Breakdown'), findsNothing);
    await login(tester, c, camcSession(contract: true));
    await tester.pumpAndSettle();
    expect(c.read(pendingPushTargetProvider), isNull);
    expect(find.text('BD-007'), findsWidgets);
  });

  testWidgets('opened-app tap while authenticated navigates', (tester) async {
    final c = await pump(tester);
    await login(tester, c, camcSession(contract: true));
    push.opened.add(const PushTap(7));
    await tester.pumpAndSettle();
    expect(find.text('BD-007'), findsWidgets);
  });

  testWidgets('departmental session clears target without navigating',
      (tester) async {
    push.initial = const PushTap(7);
    final c = await pump(tester);
    await login(tester, c, camcSession(contract: false));
    await tester.pumpAndSettle();
    expect(c.read(pendingPushTargetProvider), isNull);
    expect(find.byType(CamcBreakdownByIdScreen), findsNothing);
    expect(adapter.calls, isEmpty);
  });

  testWidgets('target is used once; later auth changes do not re-navigate',
      (tester) async {
    push.initial = const PushTap(7);
    final c = await pump(tester);
    await login(tester, c, camcSession(contract: true));
    await tester.pumpAndSettle();
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    int byIdCalls() => adapter.calls.where((x) => x.endsWith('/7/')).length;
    final before = byIdCalls();
    await c.read(authControllerProvider.notifier).handleSessionExpired();
    await login(tester, c, camcSession(contract: true));
    await tester.pumpAndSettle();
    expect(find.byType(CamcBreakdownByIdScreen), findsNothing);
    expect(byIdCalls(), before);
    expect(c.read(pendingPushTargetProvider), isNull);
  });

  testWidgets('foreground message refreshes list, snackbar Open navigates',
      (tester) async {
    final c = await pump(tester);
    await login(tester, c, camcSession(contract: true));
    c.listen(camcBreakdownListProvider, (_, __) {});
    await tester.pumpAndSettle();
    int listCalls() => adapter.calls
        .where((x) => x == 'GET /api/v1/contracts/my-camc-breakdowns/')
        .length;
    final before = listCalls();
    push.foreground.add(const PushTap(7));
    await tester.pumpAndSettle();
    expect(listCalls(), before + 1);
    expect(find.text('New CAMC breakdown'), findsOneWidget);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('BD-007'), findsWidgets);
  });

  testWidgets('target waits while the password change is pending',
      (tester) async {
    push.initial = const PushTap(7);
    final c = await pump(tester);
    await login(tester, c,
        camcSession(contract: true).copyWith(mustChangePassword: true));
    await tester.pumpAndSettle();
    expect(c.read(pendingPushTargetProvider), 7);
    expect(find.byType(CamcBreakdownByIdScreen), findsNothing);
  });

  testWidgets('departmental session ignores foreground messages',
      (tester) async {
    final c = await pump(tester);
    await login(tester, c, camcSession(contract: false));
    await tester.pumpAndSettle();
    push.foreground.add(const PushTap(7));
    await tester.pumpAndSettle();
    expect(find.text('New CAMC breakdown'), findsNothing);
    expect(adapter.calls, isEmpty);
  });

  test('logout clears the pending target', () async {
    final c = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(repo),
      localCacheServiceProvider.overrideWithValue(InMemoryLocalCacheService()),
      pushMessagingProvider.overrideWithValue(push),
    ]);
    addTearDown(c.dispose);
    c.read(pendingPushTargetProvider.notifier).set(7);
    await c.read(authControllerProvider.notifier).logout();
    expect(c.read(pendingPushTargetProvider), isNull);
  });

  test('session expiry keeps the pending target', () async {
    final c = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(repo),
      localCacheServiceProvider.overrideWithValue(InMemoryLocalCacheService()),
      pushMessagingProvider.overrideWithValue(push),
    ]);
    addTearDown(c.dispose);
    c.read(pendingPushTargetProvider.notifier).set(7);
    await c.read(authControllerProvider.notifier).handleSessionExpired();
    expect(c.read(pendingPushTargetProvider), 7);
  });
}
