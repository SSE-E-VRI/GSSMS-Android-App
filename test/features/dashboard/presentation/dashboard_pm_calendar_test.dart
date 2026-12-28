import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/core/theme/app_theme.dart';
import 'package:gssms_mobile/features/auth/domain/models/auth_role.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:gssms_mobile/features/dashboard/data/dashboard_repository.dart';
import 'package:gssms_mobile/features/dashboard/domain/models/dashboard_models.dart';
import 'package:gssms_mobile/features/dashboard/presentation/controllers/dashboard_controller.dart';
import 'package:gssms_mobile/features/dashboard/presentation/screens/dashboard_screen.dart';
import 'package:gssms_mobile/features/pending_actions/presentation/screens/pending_actions_screen.dart';
import 'package:mocktail/mocktail.dart';
import '../../../helpers/fake_auth.dart';

class MockDashboardRepository extends Mock implements IDashboardRepository {}

const _attention = AttentionSummary(
  overdue: [AttentionItem(id: 1, masterName: 'Overdue job', daysOverdue: 3)],
  plannedWithin7d: [
    AttentionItem(
      id: null,
      masterName: 'Planned work',
      stationName: 'Pennadam',
      scheduleType: 'HALF_YEARLY',
      calendarStatus: 'PLANNED',
      checklistAssigned: false,
    ),
  ],
  generationPending: [
    AttentionItem(
      id: null,
      masterName: 'Pending work',
      stationName: 'Poovanur',
      calendarStatus: 'GENERATION_PENDING',
    ),
  ],
  notInCalendar: [AttentionItem(id: 7, masterName: 'Off plan job')],
);

Future<void> _pump(WidgetTester tester, AuthRole role) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final repo = MockDashboardRepository();
  when(() => repo.fetchAttention()).thenAnswer((_) async => _attention);
  when(() => repo.fetchSummary()).thenAnswer(
      (_) async => const DashboardSummary(stats: DashboardStats()));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dashboardRepositoryProvider.overrideWithValue(repo),
        authControllerProvider.overrideWith(
          () => FakeAuthenticatedController(fakeSession(
            role: role,
            permissions: const ['dashboard.view', 'maintenance.view'],
          )),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: const DashboardScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows unraised and off-plan work outside the Overdue count',
      (tester) async {
    await _pump(tester, AuthRole.divAdmin);

    expect(find.text('1 Overdue'), findsOneWidget);
    expect(find.text('1 Due soon'), findsOneWidget);
    expect(find.text('Due in 7 Days'), findsOneWidget);
    expect(find.text('Generation pending (1)'), findsOneWidget);
    expect(find.text('Generation pending'), findsOneWidget);
    expect(find.text('Planned'), findsOneWidget);
    expect(find.text('No Half-Yearly checklist assigned'), findsOneWidget);
    expect(find.text('Not in calendar (1)'), findsOneWidget);
    expect(find.text('Not in calendar'), findsOneWidget);
  });

  testWidgets('an unraised row opens nothing and the note is admin only',
      (tester) async {
    await _pump(tester, AuthRole.depotIncharge);

    expect(find.text('No Half-Yearly checklist assigned'), findsNothing);
    await tester.tap(find.text('Poovanur'));
    await tester.tap(find.text('Pennadam'));
    await tester.pumpAndSettle();
    expect(find.byType(PendingActionsScreen), findsNothing);
  });
}
