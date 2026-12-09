import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gssms_mobile/core/auth/session_cleanup.dart';
import 'package:gssms_mobile/core/config/app_config.dart';
import 'package:gssms_mobile/core/network/dio_client.dart';
import 'package:gssms_mobile/core/push/push_navigation.dart';
import 'package:gssms_mobile/core/push/push_registration_controller.dart';
import 'package:gssms_mobile/core/storage/secure_storage_service.dart';
import 'package:gssms_mobile/core/storage/offline_session_store.dart';
import 'package:gssms_mobile/core/sync/sync_manager.dart';
import 'package:gssms_mobile/features/auth/data/auth_api_service.dart';
import 'package:gssms_mobile/features/auth/data/auth_repository.dart';
import 'package:gssms_mobile/features/auth/domain/models/auth_exceptions.dart';
import 'package:gssms_mobile/features/auth/domain/models/user_session.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_state.dart';

// Top-level Providers
final appConfigProvider = Provider<AppConfig>((ref) {
  return AppConfig.fromEnvironment();
});

final secureStorageServiceProvider = Provider<ISecureStorageService>((ref) {
  return SecureStorageService();
});

final authRepositoryProvider = Provider<IAuthRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  final storage = ref.watch(secureStorageServiceProvider);

  // Circular reference breaking: Provide callback implementations
  late final AuthRepository repository;
  late final AuthApiService apiService;

  final dio = DioClient.create(
    config: config,
    tokenProvider: () => repository.currentAccessToken,
    refreshTokenHandler: () => repository.refreshToken(),
    onSessionExpired: () async {
      var cleared = true;
      try {
        await repository.expireSession();
      } catch (_) {
        cleared = false;
      }
      await ref
          .read(authControllerProvider.notifier)
          .handleSessionExpired(null, cleared);
    },
    onPasswordChangeRequired: () {
      ref.read(authControllerProvider.notifier).requirePasswordChange();
    },
    onSessionInvalidated: (reason, code) async {
      var cleared = true;
      try {
        await repository.expireSession();
      } catch (_) {
        cleared = false;
      }
      await ref
          .read(authControllerProvider.notifier)
          .handleSessionExpired(reason, cleared, code);
    },
  );

  apiService = AuthApiService(
    dio,
    refreshDio: DioClient.createRefreshClient(config: config),
  );
  repository = AuthRepository(
    apiService: apiService,
    secureStorage: storage,
    cacheService: ref.watch(localCacheServiceProvider),
    offlineSessionStore: SecureOfflineSessionStore(),
    onSessionRefreshed: (session, previous) {
      return ref
          .read(authControllerProvider.notifier)
          .onAccessTokenRefreshed(session, previous);
    },
  );
  return repository;
});

final authControllerProvider = NotifierProvider<AuthController, AuthState>(() {
  return AuthController();
});

class AuthController extends Notifier<AuthState> {
  String? _pendingPassword;

  // Boxed generation token so stale async completions can be ignored
  // (last-writer-wins would let a stale login overwrite a logout).
  Object _opGenBox = Object();

  @override
  AuthState build() {
    ref.onDispose(() {
      _pendingPassword = null;
    });
    return const AuthInitial();
  }

  IAuthRepository get _repository => ref.read(authRepositoryProvider);

  /// Restore existing session on app launch
  Future<void> restoreSession() async {
    final op = _opGenBox = Object();
    state = const AuthLoading('Restoring session...');
    try {
      final session = await _repository.restoreSession();
      if (!identical(op, _opGenBox)) return;
      if (session != null) {
        state = Authenticated(session);
      } else {
        state = const Unauthenticated();
      }
    } on GuestExpiredException catch (e) {
      if (!identical(op, _opGenBox)) return;
      state = AuthError(e.message, code: e.code);
    } on ContractExpiredException catch (e) {
      if (!identical(op, _opGenBox)) return;
      state = AuthError(e.message, code: e.code);
    } catch (_) {
      if (!identical(op, _opGenBox)) return;
      state = const Unauthenticated();
    }
  }

  /// Revalidate before leaving the restricted offline mode or replaying work.
  Future<void> reconnectOfflineSession() async {
    final previous = state;
    if (previous is! Authenticated || !previous.session.isOffline) return;
    final op = _opGenBox = Object();
    UserSession? session;
    try {
      session = await _repository.restoreSession();
    } catch (_) {
      // A transient storage error must not grant a new session or lose work.
      return;
    }
    if (!identical(op, _opGenBox)) return;
    if (session != null) {
      await onAccessTokenRefreshed(session, previous.session);
    } else {
      await expireOfflineSession();
    }
  }

  Future<void> expireOfflineSession() async {
    final current = state;
    if (current is! Authenticated || !current.session.isOffline) return;
    var cleared = true;
    try {
      await _repository.expireSession();
    } catch (_) {
      cleared = false;
    }
    await handleSessionExpired(
        'Offline access ended. Connect and sign in again; queued work is kept.',
        cleared);
  }

  /// Complete forced password change (BR-06, D40) and unlock the app.
  Future<void> completeForcedPasswordChange({
    required String currentPassword,
    required String newPassword,
  }) async {
    final op = _opGenBox = Object();
    final session = await _repository.changeOwnPassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
    if (!identical(op, _opGenBox)) return;
    state = Authenticated(session);
  }

  /// Force password change screen when server returns 403 PASSWORD_CHANGE_REQUIRED.
  void requirePasswordChange() {
    if (state is Authenticated) {
      final current = (state as Authenticated).session;
      if (!current.mustChangePassword) {
        state = Authenticated(current.copyWith(mustChangePassword: true));
      }
    }
  }

  /// Perform initial login with username & password
  Future<void> login(String username, String password) async {
    if (username.trim().isEmpty || password.isEmpty) {
      state = const AuthError('Please enter username and password');
      return;
    }

    final op = _opGenBox = Object();
    state = const AuthLoading('Signing in...');
    try {
      final session = await _repository.login(
        username: username,
        password: password,
      );
      if (!identical(op, _opGenBox)) return;
      _pendingPassword = null;
      state = Authenticated(session);
    } on TwoFactorRequiredException {
      if (!identical(op, _opGenBox)) return;
      _pendingPassword = password;
      state = OtpRequired(username: username);
    } on AuthException catch (e) {
      if (!identical(op, _opGenBox)) return;
      _pendingPassword = null;
      state = AuthError(e.message, code: e.code);
    } catch (e, st) {
      // Never swallow the cause silently: this branch is the one that hid a
      // config error behind a generic message during the 2026-10-23 audit.
      if (kDebugMode) debugPrint('Unexpected sign-in failure: $e\n$st');
      if (!identical(op, _opGenBox)) return;
      _pendingPassword = null;
      state = const AuthError(
          'An unexpected authentication error occurred. Please try again.');
    }
  }

  /// Perform login with email and OTP code
  Future<void> loginWithOtp(String email, String otp) async {
    if (email.trim().isEmpty || otp.trim().isEmpty) {
      state = const AuthError('Please enter email and OTP code');
      return;
    }

    final op = _opGenBox = Object();
    state = const AuthLoading('Signing in with OTP...');
    try {
      final session = await _repository.loginWithOtp(
        email: email.trim().toLowerCase(),
        otp: otp.trim(),
      );
      if (!identical(op, _opGenBox)) return;
      _pendingPassword = null;
      state = Authenticated(session);
    } on UnauthorizedException catch (e) {
      // Stale login that a concurrent logout superseded — do not surface
      // "expired" to a user who is not logging in anymore.
      if (!identical(op, _opGenBox)) return;
      _pendingPassword = null;
      state = AuthError(e.message, code: e.code);
      rethrow;
    } on AuthException catch (e) {
      if (!identical(op, _opGenBox)) return;
      _pendingPassword = null;
      state = AuthError(e.message, code: e.code);
      rethrow;
    } catch (e, st) {
      // Never swallow the cause silently: this branch is the one that hid a
      // config error behind a generic message during the 2026-10-23 audit.
      if (kDebugMode) debugPrint('Unexpected sign-in failure: $e\n$st');
      if (!identical(op, _opGenBox)) return;
      _pendingPassword = null;
      const err = AuthError(
          'An unexpected authentication error occurred. Please try again.');
      state = err;
      throw const AuthException(
          'An unexpected authentication error occurred. Please try again.');
    }
  }

  /// Submit OTP code when challenge is requested
  Future<void> submitOtp(String otp) async {
    final currentState = state;
    final pendingPassword = _pendingPassword;
    if (currentState is! OtpRequired || pendingPassword == null) {
      state = const AuthError(
          'No active 2FA challenge found. Please sign in again.');
      return;
    }

    if (otp.trim().isEmpty) {
      state = OtpRequired(
        username: currentState.username,
        errorMessage: 'Please enter the 6-digit 2FA code',
      );
      return;
    }

    final op = _opGenBox = Object();
    // Retain OtpRequired view while verifying to prevent flickering
    state = OtpRequired(
      username: currentState.username,
      isSubmitting: true,
    );

    try {
      final session = await _repository.login(
        username: currentState.username,
        password: pendingPassword,
        otp: otp.trim(),
      );
      if (!identical(op, _opGenBox)) return;
      _pendingPassword = null;
      state = Authenticated(session);
    } on InvalidOtpException catch (e) {
      if (!identical(op, _opGenBox)) return;
      state = OtpRequired(
        username: currentState.username,
        errorMessage: e.message,
        isSubmitting: false,
      );
    } on AuthException catch (e) {
      if (!identical(op, _opGenBox)) return;
      _pendingPassword = null;
      state = AuthError(e.message, code: e.code);
    } catch (e, st) {
      // Never swallow the cause silently: this branch is the one that hid a
      // config error behind a generic message during the 2026-10-23 audit.
      if (kDebugMode) debugPrint('Unexpected sign-in failure: $e\n$st');
      if (!identical(op, _opGenBox)) return;
      _pendingPassword = null;
      state = const AuthError('Failed to verify 2FA code. Please try again.');
    }
  }

  /// Cancel OTP challenge and return to standard login
  void cancelOtp() {
    _pendingPassword = null;
    state = const Unauthenticated();
  }

  /// Clear error state
  void clearError() {
    if (state is AuthError) {
      state = const Unauthenticated();
    }
  }

  /// Silent token refresh: push the new JWT claims into UI gates, and drop
  /// cached operational data when identity, permissions, or org scope changed.
  Future<void> onAccessTokenRefreshed(
    UserSession session,
    UserSession? previous,
  ) async {
    final authChanged =
        previous != null && session.authorizationChangedFrom(previous);
    if (authChanged) {
      // Different user: full wipe. Same user with changed permissions/scope:
      // drop read caches only and keep the offline queue.
      final userChanged = session.userId != previous.userId;
      await clearOperationalSession(ref, preserveOfflineQueue: !userChanged);
    }
    if (state is Authenticated) {
      state = Authenticated(session);
    }
  }

  /// Triggered by interceptor when token refresh fails or guest access expires
  Future<void> handleSessionExpired(
      [String? reason, bool credentialsCleared = true, String? code]) async {
    _opGenBox = Object();
    _pendingPassword = null;
    try {
      ref.read(syncManagerProvider.notifier).invalidateSessionBoundWork();
    } catch (_) {}
    // Surface a failed wipe (contract of clearOperationalSession): the user
    // must be able to see that prior offline data may still be on the device.
    await _pushSignOut(expired: true);
    final wiped =
        await clearOperationalSession(ref, preserveOfflineQueue: true);
    state = AuthError(
      (reason ?? 'Your session has expired. Please log in again.') +
          (wiped && credentialsCleared
              ? ''
              : ' Saved credentials or offline data could not be cleared. Retry sign-out before sharing this device.'),
      code: wiped && credentialsCleared
          ? (code ?? 'SESSION_EXPIRED')
          : 'SIGN_OUT_FAILED',
    );
  }

  Future<void> _pushSignOut({required bool expired}) async {
    try {
      final push = ref.read(pushRegistrationProvider.notifier);
      await (expired ? push.onSessionExpired() : push.signOut());
    } catch (_) {}
  }

  /// Retry the credential cleanup after a session expiry whose cleanup only
  /// partly succeeded. Keeps the offline outbox (unlike [logout]).
  Future<void> retrySessionSignOut() async {
    var cleared = true;
    try {
      await _repository.expireSession();
    } catch (_) {
      cleared = false;
    }
    await handleSessionExpired(null, cleared);
  }

  /// Update profile picture in current session
  void updateSessionProfilePicture(String? newUrl) {
    if (state is Authenticated) {
      final currentSession = (state as Authenticated).session;
      final updatedSession = currentSession.copyWith(
        profilePicture: newUrl,
        clearProfilePicture: newUrl == null,
      );
      state = Authenticated(updatedSession);
    }
  }

  /// Log out user and clear stored credentials
  Future<void> logout() async {
    _opGenBox = Object();
    _pendingPassword = null;
    state = const AuthLoading('Signing out...');
    try {
      ref.read(pendingPushTargetProvider.notifier).clear();
    } catch (_) {}
    var credentialsCleared = true;
    // Unregister the push token while the access token is still valid.
    await _pushSignOut(expired: false);
    try {
      await _repository.logout();
    } catch (_) {
      credentialsCleared = false;
    }
    final wiped = await clearOperationalSession(ref);
    state = credentialsCleared && wiped
        ? const Unauthenticated()
        : const AuthError(
            'Sign-out could not clear saved credentials or offline data. Please retry before sharing this device.',
            code: 'SIGN_OUT_FAILED');
  }
}
