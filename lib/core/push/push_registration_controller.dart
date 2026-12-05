import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gssms_mobile/core/push/push_device_api.dart';
import 'package:gssms_mobile/core/push/push_messaging.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kPushPermissionAskedKey = 'push_permission_asked_v1';

/// Per-step timeout for best-effort unregister / deleteToken on sign-out.
final pushSignOutTimeoutProvider =
    Provider<Duration>((ref) => const Duration(seconds: 3));

final pushRegistrationProvider =
    NotifierProvider<PushRegistrationController, bool>(
        PushRegistrationController.new);

/// Keeps this device's push token registered for signed-in, online contract
/// staff only. State is true while a token is registered. Never throws and
/// never surfaces anything in the UI.
class PushRegistrationController extends Notifier<bool> {
  StreamSubscription<String>? _refreshSub;
  String? _currentToken;
  bool _tokenTouched = false;
  int _gen = 0;

  @override
  bool build() {
    ref.onDispose(() {
      _gen++;
      _refreshSub?.cancel();
      _refreshSub = null;
    });
    return false;
  }

  /// Fed from app.dart's auth subscription (not listened to here: the auth
  /// controller reads this provider on logout, so depending on it would be
  /// circular).
  void onAuthChanged(AuthState? previous, AuthState next) {
    final was = previous != null && _eligible(previous);
    final now = _eligible(next);
    if (now && !was) {
      unawaited(_start());
    } else if (!now && was) {
      _stopListening();
    }
  }

  static bool _eligible(AuthState s) =>
      s is Authenticated &&
      !s.session.isOffline &&
      s.session.isContractStaff &&
      !s.session.mustChangePassword;

  PushMessaging get _messaging => ref.read(pushMessagingProvider);

  void _log(String m) {
    if (kDebugMode) debugPrint('Push: $m');
  }

  void _stopListening() {
    _gen++;
    _refreshSub?.cancel();
    _refreshSub = null;
  }

  Future<void> _start() async {
    final gen = ++_gen;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (gen != _gen) return;
      if (!(prefs.getBool(kPushPermissionAskedKey) ?? false)) {
        await prefs.setBool(kPushPermissionAskedKey, true);
        await _messaging.requestPermission();
        if (gen != _gen) return;
      }
      _tokenTouched = true;
      final token = await _messaging.getToken();
      if (gen != _gen) return;
      if (token == null || token.isEmpty) return;
      _currentToken = token;
      await _register(token);
      if (gen != _gen) return;
      unawaited(_refreshSub?.cancel());
      _refreshSub = _messaging.onTokenRefresh.listen((t) {
        if (t.isEmpty) return;
        _currentToken = t;
        unawaited(_register(t));
      }, onError: (Object e) => _log('token refresh error: $e'));
    } catch (e) {
      _log('registration failed: $e');
    }
  }

  Future<void> _register(String token) async {
    try {
      await ref.read(pushDeviceApiProvider).register(token);
      state = true;
    } catch (e) {
      _log('register failed: $e');
    }
  }

  /// Logout path: unregister (needs the still-valid access token), then delete
  /// the local token. Best effort; never throws.
  Future<void> signOut() async {
    _stopListening();
    final token = _currentToken;
    final touched = _tokenTouched;
    final timeout = ref.read(pushSignOutTimeoutProvider);
    if (token != null) {
      try {
        await ref
            .read(pushDeviceApiProvider)
            .unregister(token)
            .timeout(timeout);
      } catch (e) {
        _log('unregister failed: $e');
      }
    }
    if (touched) await _deleteToken(timeout);
    _clear();
  }

  /// Forced-expiry path: no HTTP (the token is no longer valid), just delete.
  Future<void> onSessionExpired() async {
    _stopListening();
    final touched = _tokenTouched;
    if (touched) {
      await _deleteToken(ref.read(pushSignOutTimeoutProvider));
    }
    _clear();
  }

  Future<void> _deleteToken(Duration timeout) async {
    try {
      await _messaging.deleteToken().timeout(timeout);
    } catch (e) {
      _log('deleteToken failed: $e');
    }
  }

  void _clear() {
    _currentToken = null;
    _tokenTouched = false;
    if (state) state = false;
  }
}
