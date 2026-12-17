// Regression tests for the 2026-12-17 field UI/UX audit.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/core/data/lookup_options_service.dart';
import 'package:gssms_mobile/core/database/local_cache_service.dart';
import 'package:gssms_mobile/core/sync/sync_manager.dart';
import 'package:gssms_mobile/core/theme/app_theme.dart';
import 'package:gssms_mobile/features/assets/data/asset_api_service.dart';
import 'package:gssms_mobile/features/auth/data/auth_repository.dart';
import 'package:gssms_mobile/features/auth/domain/models/auth_role.dart';
import 'package:gssms_mobile/features/auth/domain/models/org_scope.dart';
import 'package:gssms_mobile/features/auth/domain/models/user_session.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_state.dart';
import 'package:gssms_mobile/features/complaints/data/complaint_repository.dart';
import 'package:gssms_mobile/features/complaints/domain/models/complaint.dart';
import 'package:gssms_mobile/features/complaints/presentation/controllers/complaint_controllers.dart';
import 'package:gssms_mobile/features/complaints/presentation/screens/complaint_create_screen.dart';
import 'package:gssms_mobile/features/complaints/presentation/screens/complaint_detail_screen.dart';
import 'package:gssms_mobile/features/dashboard/domain/models/dashboard_models.dart';
import 'package:gssms_mobile/features/dashboard/presentation/controllers/dashboard_controller.dart';
import 'package:gssms_mobile/features/dashboard/presentation/controllers/dashboard_state.dart';
import 'package:gssms_mobile/features/dashboard/presentation/widgets/status_donut_chart.dart';
import 'package:gssms_mobile/features/home/presentation/screens/home_screen.dart';
import 'package:gssms_mobile/features/inspections/data/inspection_repository.dart';
import 'package:gssms_mobile/features/inspections/presentation/controllers/inspection_controllers.dart';
import 'package:gssms_mobile/features/inspections/presentation/screens/inspection_create_screen.dart';
import 'package:gssms_mobile/features/reports/data/infrastructure_options_service.dart';
import 'package:gssms_mobile/features/reports/domain/models/infrastructure_option.dart';
import 'package:gssms_mobile/features/reports/presentation/controllers/reports_controller.dart';
import 'package:mocktail/mocktail.dart';

class _MockComplaints extends Mock implements IComplaintRepository {}

class _MockInspections extends Mock implements IInspectionRepository {}

class _MockLookups extends Mock implements LookupOptionsService {}

class _MockInfra extends Mock implements InfrastructureOptionsService {}

class _MockAssets extends Mock implements AssetApiService {}

class _MockAuthRepo extends Mock implements IAuthRepository {}

class _Auth extends AuthController {
  _Auth(this._session);
  final UserSession _session;

  @override
  AuthState build() => Authenticated(_session);
}

class _Dashboard extends DashboardController {
  _Dashboard(this._open);
  final int _open;

  @override
  DashboardState build() => DashboardLoaded(
        attention: const AttentionSummary(),
        summary: DashboardSummary(
          stats: DashboardStats(openComplaintCount: _open),
        ),
      );

  @override
  Future<void> loadDashboard() async {}
}

const _session = UserSession(
  accessToken: 'test_token',
  username: 'depot_incharge',
  primaryRole: AuthRole.depotIncharge,
  roles: [AuthRole.depotIncharge],
  permissions: [
    'complaints.view',
    'complaints.create',
    'complaints.edit',
    'inspections.view',
    'inspections.create',
    'maintenance.view',
    'dashboard.view',
  ],
  scope: OrgScope(level: OrgScopeLevel.depot),
);

/// The default test font is much wider than Roboto, which would make
/// overflow assertions meaningless.
Future<void> _loadRoboto() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final loader = FontLoader('Roboto');
  for (final name in ['roboto-regular', 'roboto-medium', 'roboto-bold']) {
    final file = File('$root/bin/cache/artifacts/material_fonts/$name.ttf');
    if (file.existsSync()) {
      loader.addFont(file.readAsBytes().then((b) => ByteData.view(b.buffer)));
    }
  }
  await loader.load();
}

void main() {
  setUpAll(() async {
    registerFallbackValue(InfraFilterType.station);
    await _loadRoboto();
  });

  group('create forms do not overflow', () {
    for (final width in [320.0, 360.0, 412.0]) {
      for (final scale in [1.0, 1.5, 2.0]) {
        for (final form in ['breakdown', 'inspection']) {
          testWidgets('$form at ${width.toInt()}px, text x$scale',
              (tester) async {
            tester.view.physicalSize = Size(width, 5000);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);

            final lookups = _MockLookups();
            final infra = _MockInfra();
            final assets = _MockAssets();
            when(() => lookups.fetchOptions(any()))
                .thenAnswer((_) async => const []);
            when(() => infra.fetchOptions(any(), depotId: any(named: 'depotId')))
                .thenAnswer((_) async => const []);
            when(() => assets.getAssets(stationId: any(named: 'stationId')))
                .thenAnswer(
                    (_) async => const AssetPage(assets: [], truncated: false));

            await tester.pumpWidget(ProviderScope(
              overrides: [
                authControllerProvider.overrideWith(() => _Auth(_session)),
                complaintRepositoryProvider.overrideWithValue(_MockComplaints()),
                inspectionRepositoryProvider
                    .overrideWithValue(_MockInspections()),
                lookupOptionsServiceProvider.overrideWithValue(lookups),
                infrastructureOptionsServiceProvider.overrideWithValue(infra),
                assetApiServiceProvider.overrideWithValue(assets),
              ],
              child: MaterialApp(
                theme: AppTheme.lightTheme,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                home: form == 'breakdown'
                    ? const ComplaintCreateScreen()
                    : const InspectionCreateScreen(),
              ),
            ));
            await tester.pumpAndSettle();

            // A RenderFlex overflow is reported as a test exception.
            expect(tester.takeException(), isNull);
          });
        }
      }
    }
  });

  group('Close / Reject', () {
    const open = Complaint(
      id: 7,
      title: 'Pump Noise',
      description: 'Rattling',
      status: ComplaintStatus.open,
    );

    Future<_MockComplaints> openDialog(WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = _MockComplaints();
      when(() => repo.fetchComplaintById(7)).thenAnswer((_) async => open);
      when(() => repo.closeComplaint(
            7,
            closureReason: any(named: 'closureReason'),
            closureRemarks: any(named: 'closureRemarks'),
          )).thenAnswer((_) async => open);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          complaintRepositoryProvider.overrideWithValue(repo),
          authControllerProvider.overrideWith(() => _Auth(_session)),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ComplaintDetailScreen(complaint: open),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close / Reject'));
      await tester.pumpAndSettle();
      return repo;
    }

    testWidgets('has no preselected reason and will not submit without one',
        (tester) async {
      final repo = await openDialog(tester);
      expect(find.text('Select a reason'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Some remarks');
      await tester.tap(find.byKey(const Key('confirm_close_breakdown_button')));
      await tester.pumpAndSettle();

      expect(find.text('Select a reason.'), findsOneWidget);
      verifyNever(() => repo.closeComplaint(
            any(),
            closureReason: any(named: 'closureReason'),
            closureRemarks: any(named: 'closureRemarks'),
          ));
    });

    testWidgets('submits the chosen reason and names the action',
        (tester) async {
      final repo = await openDialog(tester);
      await tester.tap(find.byKey(const Key('close_reason_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Duplicate').last);
      await tester.pumpAndSettle();

      final confirm = find.byKey(const Key('confirm_close_breakdown_button'));
      expect(find.descendant(of: confirm, matching: find.text('Reject')),
          findsOneWidget);

      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(find.text('Remarks are mandatory.'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Same as #6');
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      verify(() => repo.closeComplaint(
            7,
            closureReason: 'DUPLICATE',
            closureRemarks: 'Same as #6',
          )).called(1);
    });
  });

  group('Home attention panel', () {
    Future<void> pumpHome(WidgetTester tester, int open) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          localCacheServiceProvider
              .overrideWithValue(InMemoryLocalCacheService()),
          authRepositoryProvider.overrideWithValue(_MockAuthRepo()),
          dashboardControllerProvider.overrideWith(() => _Dashboard(open)),
        ],
        child: const MaterialApp(home: HomeScreen(session: _session)),
      ));
      await tester.pump();
    }

    testWidgets('shows open breakdowns instead of an all-clear', (tester) async {
      await pumpHome(tester, 2);
      expect(find.text('2 open breakdowns'), findsOneWidget);
      expect(find.text('No scheduled maintenance is overdue or due this week.'),
          findsNothing);
    });

    testWidgets('shows the all-clear when nothing is open', (tester) async {
      await pumpHome(tester, 0);
      expect(find.byKey(const Key('home_open_breakdowns_panel')), findsNothing);
      expect(find.text('No scheduled maintenance is overdue or due this week.'),
          findsOneWidget);
    });
  });

  testWidgets('an empty status chart shows no synthetic count', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: const Scaffold(
        body: StatusDonutChart(title: 'Jobs', segments: [], total: 0),
      ),
    ));
    expect(find.textContaining('No Data'), findsNothing);
    expect(find.text('No Job Works to show yet.'), findsOneWidget);
  });
}
