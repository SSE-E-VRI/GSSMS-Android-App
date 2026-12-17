import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gssms_mobile/core/theme/app_theme.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:gssms_mobile/features/dashboard/data/dashboard_repository.dart';
import 'package:gssms_mobile/features/dashboard/domain/models/dashboard_models.dart';
import 'package:gssms_mobile/features/dashboard/presentation/controllers/dashboard_controller.dart';
import 'package:gssms_mobile/features/dashboard/presentation/screens/dashboard_screen.dart';
import 'package:gssms_mobile/features/dashboard/presentation/widgets/dashboard_skeleton.dart';
import 'package:gssms_mobile/features/work_orders/data/work_order_repository.dart';
import 'package:gssms_mobile/features/work_orders/domain/models/work_order.dart';
import 'package:gssms_mobile/features/work_orders/presentation/screens/work_order_detail_screen.dart';
import 'package:gssms_mobile/features/work_orders/presentation/controllers/work_order_controllers.dart';
import '../../../helpers/fake_auth.dart';

class MockDashboardRepository extends Mock implements IDashboardRepository {}
class MockWorkOrderRepository extends Mock implements IWorkOrderRepository {}

void main() {
  late MockDashboardRepository mockRepo;

  setUp(() {
    mockRepo = MockDashboardRepository();
  });

  group('DashboardScreen Widget Tests', () {
    testWidgets('renders Dashboard header, attention section and KPI metrics under AppTheme', (tester) async {
      const attention = AttentionSummary(
        overdue: [
          AttentionItem(id: 1, masterName: 'Monthly Transformer Check', stationName: 'Sendurai', daysOverdue: 3),
        ],
        dueSoon: [],
      );
      const summary = DashboardSummary(
        stats: DashboardStats(
          totalWorkOrders: 15,
          complianceRate: 88.0,
          pendingTaskCount: 4,
          openComplaintCount: 2,
        ),
      );

      when(() => mockRepo.fetchAttention()).thenAnswer((_) async => attention);
      when(() => mockRepo.fetchSummary()).thenAnswer((_) async => summary);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dashboardRepositoryProvider.overrideWithValue(mockRepo),
            authControllerProvider.overrideWith(
              () => FakeAuthenticatedController(fakeSession(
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

      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text('Attention Required'), findsOneWidget);
      expect(find.text('Monthly Transformer Check'), findsOneWidget);
      expect(find.text('Sendurai'), findsOneWidget);
      // The new Pending Actions card lengthens the list, so lower sections
      // are lazily built on scroll — drive the outer Scrollable explicitly
      // (the inner KPI GridView is a second Scrollable, so the default
      // scrollable finder is ambiguous).
      await tester.scrollUntilVisible(find.text('Pending Actions'), 300,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dashboard_pending_actions')), findsOneWidget);
      // KPI overview now leads the screen — scroll back up to it.
      await tester.scrollUntilVisible(find.text('Overview'), -300,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('Compliance Rate'), findsOneWidget);
      expect(find.text('88.0%'), findsOneWidget);
    });

    testWidgets('shows due-soon badge, type stats and itemised pending actions', (tester) async {
      const attention = AttentionSummary(
        overdue: [],
        dueSoon: [
          AttentionItem(id: 2, masterName: 'LC Gate check', stationName: 'TPJ', dueDate: null),
        ],
      );
      const summary = DashboardSummary(
        stats: DashboardStats(
          totalWorkOrders: 6,
          complianceRate: 70.0,
          typeStats: [MaintenanceTypeStat(label: 'Preventive', count: 4, percentage: 66.0)],
        ),
        pendingTasks: [
          PendingAction(id: 9, kind: PendingActionKind.verification, title: 'Verify TR-01 job', subtitle: 'VRI', workOrderId: 101),
        ],
      );

      when(() => mockRepo.fetchAttention()).thenAnswer((_) async => attention);
      when(() => mockRepo.fetchSummary()).thenAnswer((_) async => summary);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dashboardRepositoryProvider.overrideWithValue(mockRepo),
            authControllerProvider.overrideWith(
              () => FakeAuthenticatedController(fakeSession(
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

      expect(find.byKey(const Key('attention_due_soon_badge')), findsOneWidget);
      expect(find.text('Due in 7 Days'), findsOneWidget);
      await tester.scrollUntilVisible(
          find.byKey(const Key('dashboard_type_stats')), 300,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dashboard_type_stats')), findsOneWidget);
      expect(find.textContaining('Preventive'), findsOneWidget);
      // Pending rows lead with the place; the task name moves to the
      // subtitle. Pending Actions now sits above the charts, so scroll up.
      await tester.scrollUntilVisible(find.text('VRI'), -300,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('VRI'), findsOneWidget);
      expect(find.textContaining('Verify TR-01 job'), findsOneWidget);
    });

    Future<void> pumpSummary(WidgetTester tester, DashboardSummary summary) async {
      when(() => mockRepo.fetchAttention())
          .thenAnswer((_) async => const AttentionSummary());
      when(() => mockRepo.fetchSummary()).thenAnswer((_) async => summary);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dashboardRepositoryProvider.overrideWithValue(mockRepo),
            authControllerProvider.overrideWith(
              () => FakeAuthenticatedController(fakeSession(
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

    testWidgets('Scheduled Tasks KPI shows scheduled_task_count when the payload has it',
        (tester) async {
      await pumpSummary(
        tester,
        const DashboardSummary(
          stats: DashboardStats(pendingTaskCount: 9, scheduledTaskCount: 3),
        ),
      );
      expect(find.text('Scheduled Tasks', skipOffstage: false), findsOneWidget);
      expect(find.text('3', skipOffstage: false), findsOneWidget);
      expect(find.text('9', skipOffstage: false), findsNothing);
    });

    testWidgets('Scheduled Tasks KPI falls back to pending_task_count for an old payload',
        (tester) async {
      await pumpSummary(
        tester,
        const DashboardSummary(stats: DashboardStats(pendingTaskCount: 9)),
      );
      expect(find.text('9', skipOffstage: false), findsOneWidget);
    });

    testWidgets('itemised pending list hides breakdown rows', (tester) async {
      await pumpSummary(
        tester,
        const DashboardSummary(
          stats: DashboardStats(pendingTaskCount: 2, scheduledTaskCount: 1),
          pendingTasks: [
            PendingAction(id: 1, kind: PendingActionKind.task, title: 'Scheduled PM row'),
            PendingAction(
                id: 2,
                kind: PendingActionKind.task,
                title: 'Breakdown backing row',
                isBreakdown: true),
          ],
        ),
      );
      await tester.scrollUntilVisible(find.text('Scheduled PM row'), 300,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('Scheduled PM row'), findsOneWidget);
      expect(find.text('Breakdown backing row', skipOffstage: false), findsNothing);
    });

    testWidgets('session=null shows permission denied and no pending work-order rows',
        (tester) async {
      when(() => mockRepo.fetchAttention())
          .thenAnswer((_) async => const AttentionSummary());
      when(() => mockRepo.fetchSummary()).thenAnswer(
        (_) async => const DashboardSummary(
          stats: DashboardStats(pendingTaskCount: 4),
          pendingTasks: [
            PendingAction(
                id: 9,
                kind: PendingActionKind.verification,
                title: 'Verify TR-01 job',
                workOrderId: 101),
          ],
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [dashboardRepositoryProvider.overrideWithValue(mockRepo)],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const DashboardScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('You do not have permission to view this screen.'),
          findsOneWidget);
      expect(find.text('Verify TR-01 job'), findsNothing);
      expect(find.byKey(const Key('dashboard_pending_actions')), findsNothing);
    });

    testWidgets('dashboard.view without maintenance.view does not open Job Work detail',
        (tester) async {
      const summary = DashboardSummary(
        stats: DashboardStats(totalWorkOrders: 1),
        pendingTasks: [
          PendingAction(
              id: 9,
              kind: PendingActionKind.verification,
              title: 'Verify TR-01 job',
              workOrderId: 101),
        ],
      );
      when(() => mockRepo.fetchAttention())
          .thenAnswer((_) async => const AttentionSummary());
      when(() => mockRepo.fetchSummary()).thenAnswer((_) async => summary);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dashboardRepositoryProvider.overrideWithValue(mockRepo),
            authControllerProvider.overrideWith(
              () => FakeAuthenticatedController(fakeSession(
                permissions: const ['dashboard.view'],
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
      await tester.scrollUntilVisible(find.text('Verify TR-01 job'), 300,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Verify TR-01 job'));
      await tester.pumpAndSettle();

      expect(find.byType(WorkOrderDetailScreen), findsNothing);
    });

    testWidgets('Pending Actions shows 2 rows and a uniform "View all (N)" link',
        (tester) async {
      final mockWoRepo = MockWorkOrderRepository();
      when(() => mockWoRepo.fetchWorkOrders()).thenAnswer((_) async => const <WorkOrder>[]);
      final tasks = List.generate(
        10,
        (i) => PendingAction(
          id: i + 1,
          kind: PendingActionKind.verification,
          title: 'Action #$i',
          workOrderId: 100 + i,
        ),
      );
      when(() => mockRepo.fetchAttention())
          .thenAnswer((_) async => const AttentionSummary());
      when(() => mockRepo.fetchSummary()).thenAnswer(
        (_) async => DashboardSummary(
          stats: const DashboardStats(),
          pendingTasks: tasks,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dashboardRepositoryProvider.overrideWithValue(mockRepo),
            workOrderRepositoryProvider.overrideWithValue(mockWoRepo),
            authControllerProvider.overrideWith(
              () => FakeAuthenticatedController(fakeSession(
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

      final viewAll = find.byKey(const Key('open_pending_actions_button'));
      await tester.scrollUntilVisible(viewAll, 300,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();

      expect(viewAll, findsOneWidget);
      expect(find.text('View all (10)'), findsOneWidget);
      expect(find.text('Action #0'), findsOneWidget);
      expect(find.text('Action #1'), findsOneWidget);
      expect(find.text('Action #2', skipOffstage: false), findsNothing);
    });

    testWidgets('Attention Required shows 2 rows and the same "View all (N)" link',
        (tester) async {
      when(() => mockRepo.fetchAttention()).thenAnswer((_) async =>
          const AttentionSummary(
            overdue: [
              AttentionItem(id: 1, masterName: 'M', stationName: 'Alpha', daysOverdue: 3),
              AttentionItem(id: 2, masterName: 'M', stationName: 'Bravo', daysOverdue: 2),
            ],
            dueSoon: [
              AttentionItem(id: 3, masterName: 'M', stationName: 'Charlie'),
            ],
          ));
      when(() => mockRepo.fetchSummary()).thenAnswer(
          (_) async => const DashboardSummary(stats: DashboardStats()));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dashboardRepositoryProvider.overrideWithValue(mockRepo),
            authControllerProvider.overrideWith(
              () => FakeAuthenticatedController(fakeSession(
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
      final viewAll = find.byKey(const Key('dashboard_attention_view_all'));
      await tester.scrollUntilVisible(viewAll, 300,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Bravo'), findsOneWidget);
      expect(find.text('Charlie', skipOffstage: false), findsNothing);
      expect(find.text('View all (3)'), findsOneWidget);
    });

    testWidgets('DashboardLoading state renders DashboardSkeleton', (tester) async {
      final completer = Completer<AttentionSummary>();
      when(() => mockRepo.fetchAttention()).thenAnswer((_) => completer.future);
      when(() => mockRepo.fetchSummary()).thenAnswer((_) => Completer<DashboardSummary>().future);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dashboardRepositoryProvider.overrideWithValue(mockRepo),
            authControllerProvider.overrideWith(
              () => FakeAuthenticatedController(fakeSession(
                permissions: const ['dashboard.view'],
              )),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const DashboardScreen(),
          ),
        ),
      );

      await tester.pump();
      expect(find.byType(DashboardSkeleton), findsOneWidget);
    });
  });
}
