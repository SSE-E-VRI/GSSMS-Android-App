// firebase_messaging 17 deprecates getToken/onTokenRefresh/deleteToken in favour
// of FID direct-send (register/onRegistered). The backend sends to classic FCM
// registration tokens, so the token API is used deliberately.
// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'push_config.dart';

/// A tapped (or foreground) CAMC breakdown notification.
@immutable
class PushTap {
  const PushTap(this.callId);

  final int callId;

  static const camcBreakdownType = 'camc_breakdown';

  /// Accepts only `type == camc_breakdown` with a positive integer `call_id`
  /// (FCM data values arrive as strings, so a numeric string is fine).
  static PushTap? tryParse(Map<String, dynamic>? data) {
    if (data == null || data['type'] != camcBreakdownType) return null;
    final raw = data['call_id'];
    final int? id = raw is int
        ? raw
        : raw is String
            ? int.tryParse(raw.trim())
            : null;
    if (id == null || id <= 0) return null;
    return PushTap(id);
  }

  @override
  bool operator ==(Object other) => other is PushTap && other.callId == callId;

  @override
  int get hashCode => callId.hashCode;
}

abstract class PushMessaging {
  Future<void> init();
  Future<bool> requestPermission();
  Future<String?> getToken();
  Stream<String> get onTokenRefresh;
  Stream<PushTap> get onForegroundMessage;
  Stream<PushTap> get onOpenedApp;
  Future<PushTap?> getInitialTap();
  Future<void> deleteToken();
}

/// Used when push is not configured or Firebase failed to start.
class NoopPushMessaging implements PushMessaging {
  const NoopPushMessaging();

  @override
  Future<void> init() async {}
  @override
  Future<bool> requestPermission() async => false;
  @override
  Future<String?> getToken() async => null;
  @override
  Stream<String> get onTokenRefresh => const Stream<String>.empty();
  @override
  Stream<PushTap> get onForegroundMessage => const Stream<PushTap>.empty();
  @override
  Stream<PushTap> get onOpenedApp => const Stream<PushTap>.empty();
  @override
  Future<PushTap?> getInitialTap() async => null;
  @override
  Future<void> deleteToken() async {}
}

/// Real implementation; only constructed after Firebase initialised.
class FirebasePushMessaging implements PushMessaging {
  FirebasePushMessaging([FirebaseMessaging? messaging])
      : _messaging = messaging;

  FirebaseMessaging? _messaging;
  FirebaseMessaging get _m => _messaging ??= FirebaseMessaging.instance;

  @override
  Future<void> init() async {
    await _m.setAutoInitEnabled(true);
  }

  @override
  Future<bool> requestPermission() async {
    final settings = await _m.requestPermission();
    final status = settings.authorizationStatus;
    return status == AuthorizationStatus.authorized ||
        status == AuthorizationStatus.provisional;
  }

  @override
  Future<String?> getToken() => _m.getToken();

  @override
  Stream<String> get onTokenRefresh => _m.onTokenRefresh;

  @override
  Stream<PushTap> get onForegroundMessage => FirebaseMessaging.onMessage
      .map((m) => PushTap.tryParse(m.data))
      .where((t) => t != null)
      .cast<PushTap>();

  @override
  Stream<PushTap> get onOpenedApp => FirebaseMessaging.onMessageOpenedApp
      .map((m) => PushTap.tryParse(m.data))
      .where((t) => t != null)
      .cast<PushTap>();

  @override
  Future<PushTap?> getInitialTap() async {
    final m = await _m.getInitialMessage();
    return m == null ? null : PushTap.tryParse(m.data);
  }

  @override
  Future<void> deleteToken() => _m.deleteToken();
}

/// Start-up helper: initialises Firebase only when configured; never throws
/// and never waits more than [timeout].
class PushBootstrap {
  PushBootstrap._();

  static Future<PushMessaging> init({
    PushConfig config = const PushConfig(),
    Future<void> Function(FirebaseOptions options)? initializeFirebase,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    if (!config.isConfigured) return const NoopPushMessaging();
    try {
      final initialize = initializeFirebase ??
          (FirebaseOptions o) => Firebase.initializeApp(options: o);
      await initialize(config.toFirebaseOptions()).timeout(timeout);
      final messaging = FirebasePushMessaging();
      await messaging.init().timeout(timeout);
      return messaging;
    } catch (e) {
      if (kDebugMode) debugPrint('Push disabled: Firebase init failed: $e');
      return const NoopPushMessaging();
    }
  }
}

final pushMessagingProvider =
    Provider<PushMessaging>((ref) => const NoopPushMessaging());
