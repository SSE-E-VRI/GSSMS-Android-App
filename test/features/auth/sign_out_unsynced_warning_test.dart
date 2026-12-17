import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/core/database/local_cache_service.dart';
import 'package:gssms_mobile/core/theme/app_theme.dart';
import 'package:gssms_mobile/features/auth/data/auth_repository.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:gssms_mobile/features/auth/presentation/screens/change_password_screen.dart';
import 'package:gssms_mobile/features/auth/presentation/screens/login_screen.dart';
import 'package:gssms_mobile/core/sync/sync_manager.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockRepo extends Mock implements IAuthRepository {}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('forced change-password Sign Out asks before wiping the queue',
      (tester) async {
    final repo = _MockRepo();
    when(() => repo.logout()).thenAnswer((_) async {});
    when(() => repo.currentSession).thenReturn(null);
    when(() => repo.currentAccessToken).thenReturn(null);
    final container = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(repo),
      localCacheServiceProvider
          .overrideWithValue(InMemoryLocalCacheService()),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: const ChangePasswordScreen(),
      ),
    ));
    await tester.tap(find.byKey(const Key('change_pw_sign_out_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('sign_out_confirm_button')), findsOneWidget);
    verifyNever(() => repo.logout());
    await tester.tap(find.byKey(const Key('sign_out_cancel_button')));
    await tester.pumpAndSettle();
    verifyNever(() => repo.logout());
  });

  testWidgets('Retry sign-out keeps the preserved queue (no logout wipe)',
      (tester) async {
    final repo = _MockRepo();
    when(() => repo.logout()).thenAnswer((_) async {});
    when(() => repo.expireSession()).thenAnswer((_) async {});
    when(() => repo.currentSession).thenReturn(null);
    when(() => repo.currentAccessToken).thenReturn(null);
    final container = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(repo),
      localCacheServiceProvider
          .overrideWithValue(InMemoryLocalCacheService()),
    ]);
    addTearDown(container.dispose);
    // A failed credential wipe after session expiry surfaces SIGN_OUT_FAILED.
    await container
        .read(authControllerProvider.notifier)
        .handleSessionExpired(null, false);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: AppTheme.lightTheme, home: const LoginScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('retry_sign_out')));
    await tester.pumpAndSettle();

    verify(() => repo.expireSession()).called(1);
    verifyNever(() => repo.logout());
  });
}
