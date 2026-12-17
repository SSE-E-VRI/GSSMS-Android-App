import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/core/push/push_config.dart';
import 'package:gssms_mobile/core/push/push_messaging.dart';

void main() {
  group('PushConfig', () {
    test('is not configured by default', () {
      expect(const PushConfig().isConfigured, isFalse);
    });

    test('needs every value and Android', () {
      const full = PushConfig(
        apiKey: 'k', appId: 'a', senderId: 's', projectId: 'p', isAndroid: true,
      );
      expect(full.isConfigured, isTrue);
      expect(full.toFirebaseOptions().projectId, 'p');
      const missing = PushConfig(
        apiKey: 'k', appId: 'a', senderId: '', projectId: 'p', isAndroid: true,
      );
      expect(missing.isConfigured, isFalse);
      const notAndroid = PushConfig(
        apiKey: 'k', appId: 'a', senderId: 's', projectId: 'p', isAndroid: false,
      );
      expect(notAndroid.isConfigured, isFalse);
    });
  });

  group('PushTap.tryParse', () {
    test('accepts int and string call_id', () {
      expect(PushTap.tryParse({'type': 'camc_breakdown', 'call_id': 7})?.callId, 7);
      expect(PushTap.tryParse({'type': 'camc_breakdown', 'call_id': '42'})?.callId, 42);
    });

    test('rejects invalid payloads', () {
      expect(PushTap.tryParse(null), isNull);
      expect(PushTap.tryParse({}), isNull);
      expect(PushTap.tryParse({'type': 'other', 'call_id': '1'}), isNull);
      expect(PushTap.tryParse({'type': 'camc_breakdown'}), isNull);
      expect(PushTap.tryParse({'type': 'camc_breakdown', 'call_id': '0'}), isNull);
      expect(PushTap.tryParse({'type': 'camc_breakdown', 'call_id': -3}), isNull);
      expect(PushTap.tryParse({'type': 'camc_breakdown', 'call_id': 'abc'}), isNull);
      expect(PushTap.tryParse({'type': 'camc_breakdown', 'call_id': '1.5'}), isNull);
      expect(PushTap.tryParse({'type': 'camc_breakdown', 'call_id': 2.0}), isNull);
    });
  });

  group('PushBootstrap', () {
    test('returns Noop and never calls Firebase when not configured', () async {
      var called = false;
      final result = await PushBootstrap.init(
        config: const PushConfig(),
        initializeFirebase: (FirebaseOptions o) async => called = true,
      );
      expect(result, isA<NoopPushMessaging>());
      expect(called, isFalse);
    });

    test('returns Noop when Firebase init throws', () async {
      final result = await PushBootstrap.init(
        config: const PushConfig(
          apiKey: 'k', appId: 'a', senderId: 's', projectId: 'p', isAndroid: true,
        ),
        initializeFirebase: (o) async => throw StateError('boom'),
      );
      expect(result, isA<NoopPushMessaging>());
    });

    test('returns Noop when Firebase init times out', () async {
      final result = await PushBootstrap.init(
        config: const PushConfig(
          apiKey: 'k', appId: 'a', senderId: 's', projectId: 'p', isAndroid: true,
        ),
        initializeFirebase: (o) => Future<void>.delayed(const Duration(seconds: 5)),
        timeout: const Duration(milliseconds: 20),
      );
      expect(result, isA<NoopPushMessaging>());
    });
  });

  test('NoopPushMessaging is safe', () async {
    const n = NoopPushMessaging();
    await n.init();
    expect(await n.requestPermission(), isFalse);
    expect(await n.getToken(), isNull);
    expect(await n.getInitialTap(), isNull);
    await n.deleteToken();
    expect(await n.onTokenRefresh.isEmpty, isTrue);
    expect(await n.onForegroundMessage.isEmpty, isTrue);
    expect(await n.onOpenedApp.isEmpty, isTrue);
  });
}
