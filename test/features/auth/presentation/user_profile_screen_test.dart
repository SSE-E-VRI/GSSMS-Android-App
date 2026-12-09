import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/core/services/profile_photo_cache.dart';
import 'package:gssms_mobile/features/auth/data/auth_repository.dart';
import 'package:gssms_mobile/features/auth/domain/models/user_profile.dart';
import 'package:gssms_mobile/features/auth/domain/models/user_session.dart';
import 'package:gssms_mobile/features/auth/domain/models/auth_role.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:gssms_mobile/features/auth/presentation/screens/user_profile_screen.dart';
import 'package:mocktail/mocktail.dart';

class MockAuthRepository extends Mock implements IAuthRepository {}

void main() {
  late MockAuthRepository mockRepository;
  late Directory testDir;

  const profile = UserProfile(
    id: 7,
    username: 'srdee',
    role: 'ADMIN',
    email: 'srdee@example.com',
    phoneNumber: '9990001111',
    designation: 'SrDEE',
  );

  const session = UserSession(
    accessToken: 'tok',
    username: 'srdee',
    userId: 7,
    primaryRole: AuthRole.maintenanceStaff,
    roles: [AuthRole.maintenanceStaff],
    permissions: [],
  );

  setUp(() {
    testDir = Directory.systemTemp.createTempSync('profile_test_dir_');
    mockRepository = MockAuthRepository();
    when(() => mockRepository.getProfile()).thenAnswer((_) async => profile);
  });

  tearDown(() {
    if (testDir.existsSync()) {
      testDir.deleteSync(recursive: true);
    }
  });

  Widget wrap(Widget child) {
    return ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(mockRepository),
        profilePhotoCacheProvider.overrideWithValue(
          ProfilePhotoCache(baseUrl: 'http://localhost:8000', storageDir: testDir),
        ),
      ],
      child: MaterialApp(home: child),
    );
  }

  testWidgets('renders email, phone, designation and password fields only', (tester) async {
    await tester.pumpWidget(wrap(const UserProfileScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Personal Information'), findsOneWidget);
    expect(find.byKey(const Key('profile_email_field')), findsOneWidget);
    expect(find.byKey(const Key('profile_phone_field')), findsOneWidget);
    expect(find.byKey(const Key('profile_designation_field')), findsOneWidget);
    expect(find.byKey(const Key('profile_save_changes_button')), findsOneWidget);

    expect(find.text('Change Password'), findsOneWidget);
    expect(find.byKey(const Key('profile_new_password_field')), findsOneWidget);
    expect(find.byKey(const Key('profile_confirm_password_field')), findsOneWidget);
    expect(find.byKey(const Key('profile_update_password_button')), findsOneWidget);

    expect(find.text('HRMS ID'), findsNothing);
    expect(find.text('Telegram Chat ID'), findsNothing);
    expect(find.text('Setup 2FA'), findsNothing);

    expect(find.text('srdee@example.com'), findsOneWidget);
    expect(find.text('9990001111'), findsOneWidget);
    expect(find.text('SrDEE'), findsOneWidget);
  });

  testWidgets('Save Changes PATCHes phone_number and designation; email is read-only', (tester) async {
    when(
      () => mockRepository.updateProfile(
        phoneNumber: any(named: 'phoneNumber'),
        designation: any(named: 'designation'),
      ),
    ).thenAnswer((_) async => profile);

    await tester.pumpWidget(wrap(const UserProfileScreen()));
    await tester.pumpAndSettle();

    final emailField = tester.widget<TextField>(find.byKey(const Key('profile_email_field')));
    expect(emailField.readOnly, isTrue);
    await tester.enterText(find.byKey(const Key('profile_phone_field')), '123');
    await tester.enterText(find.byKey(const Key('profile_designation_field')), 'DEN');
    await tester.ensureVisible(find.byKey(const Key('profile_save_changes_button')));
    await tester.tap(find.byKey(const Key('profile_save_changes_button')));
    await tester.pumpAndSettle();

    verify(
      () => mockRepository.updateProfile(
        phoneNumber: '123',
        designation: 'DEN',
      ),
    ).called(1);
    expect(find.text('Profile updated successfully!'), findsOneWidget);
  });

  testWidgets('Update Password rejects mismatched confirmation', (tester) async {
    await tester.pumpWidget(wrap(const UserProfileScreen()));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('profile_current_password_field')), 'old1');
    await tester.enterText(find.byKey(const Key('profile_new_password_field')), 'secret1');
    await tester.enterText(find.byKey(const Key('profile_confirm_password_field')), 'secret2');
    await tester.ensureVisible(find.byKey(const Key('profile_update_password_button')));
    await tester.tap(find.byKey(const Key('profile_update_password_button')));
    await tester.pump();

    expect(find.text('New passwords do not match.'), findsOneWidget);
    verifyNever(() => mockRepository.changeOwnPassword(
        currentPassword: any(named: 'currentPassword'),
        newPassword: any(named: 'newPassword')));
  });

  testWidgets('Update Password uses change-password with the current password', (tester) async {
    when(() => mockRepository.changeOwnPassword(
        currentPassword: any(named: 'currentPassword'),
        newPassword: any(named: 'newPassword'))).thenAnswer((_) async => session);

    await tester.pumpWidget(wrap(const UserProfileScreen()));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('profile_current_password_field')), 'old1');
    await tester.enterText(find.byKey(const Key('profile_new_password_field')), 'secret1');
    await tester.enterText(find.byKey(const Key('profile_confirm_password_field')), 'secret1');
    await tester.ensureVisible(find.byKey(const Key('profile_update_password_button')));
    await tester.tap(find.byKey(const Key('profile_update_password_button')));
    await tester.pumpAndSettle();

    verify(() => mockRepository.changeOwnPassword(
        currentPassword: 'old1', newPassword: 'secret1')).called(1);
    expect(find.text('Password changed successfully.'), findsOneWidget);
  });

  testWidgets('renders profile avatar with camera badge', (tester) async {
    await tester.pumpWidget(wrap(const UserProfileScreen()));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('user_profile_avatar')), findsOneWidget);
    expect(find.byKey(const Key('profile_avatar_camera_badge')), findsOneWidget);
  });

  testWidgets('tapping camera badge opens bottom sheet with Camera and Gallery options', (tester) async {
    await tester.pumpWidget(wrap(const UserProfileScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('profile_avatar_camera_badge')));
    await tester.pumpAndSettle();

    expect(find.text('Profile Photo'), findsOneWidget);
    expect(find.byKey(const Key('photo_option_camera')), findsOneWidget);
    expect(find.byKey(const Key('photo_option_gallery')), findsOneWidget);
    // Profile had no initial picture, so Remove option is not shown
    expect(find.byKey(const Key('photo_option_remove')), findsNothing);
  });

  testWidgets('bottom sheet includes Remove option when photo is present and removes photo on tap', (tester) async {
    const profileWithPic = UserProfile(
      id: 7,
      username: 'srdee',
      role: 'ADMIN',
      email: 'srdee@example.com',
      phoneNumber: '9990001111',
      designation: 'SrDEE',
      profilePicture: '/media/profile_pictures/srdee.jpg',
    );

    when(() => mockRepository.getProfile()).thenAnswer((_) async => profileWithPic);
    when(() => mockRepository.updateUserPhoto(null)).thenAnswer(
      (_) async => profileWithPic.copyWith(clearProfilePicture: true),
    );

    await tester.pumpWidget(wrap(const UserProfileScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('profile_avatar_camera_badge')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('photo_option_remove')), findsOneWidget);

    await tester.tap(find.byKey(const Key('photo_option_remove')));
    await tester.pumpAndSettle();

    verify(() => mockRepository.updateUserPhoto(null)).called(1);
    expect(find.text('Profile photo removed.'), findsOneWidget);
  });
}
