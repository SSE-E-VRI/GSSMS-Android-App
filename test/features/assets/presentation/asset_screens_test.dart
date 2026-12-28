import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/features/assets/data/asset_api_service.dart';
import 'package:gssms_mobile/features/assets/data/asset_repository.dart';
import 'package:gssms_mobile/features/assets/domain/models/asset.dart';
import 'package:gssms_mobile/features/assets/domain/models/asset_maintenance_summary.dart';
import 'package:gssms_mobile/features/assets/presentation/controllers/asset_controllers.dart';
import 'package:gssms_mobile/features/assets/presentation/screens/asset_detail_screen.dart';
import 'package:gssms_mobile/features/assets/presentation/screens/asset_list_screen.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:mocktail/mocktail.dart';
import '../../../helpers/fake_auth.dart';

class MockAssetRepository extends Mock implements IAssetRepository {}

void main() {
  group('Asset Screens Widget Tests', () {
    late MockAssetRepository mockRepo;

    const testAssets = [
      Asset(
        id: 42,
        uniqueId: 'VRI-STN-CLS-MAIN-001',
        assetTypeName: 'Main Panel',
        assetCategoryName: 'CLS Panels',
        criticality: AssetCriticality.critical,
        stationName: 'VRI',
        make: 'SUNTRON',
      ),
    ];

    setUp(() {
      mockRepo = MockAssetRepository();
    });

    testWidgets('AssetListScreen renders asset card and QR action', (tester) async {
      when(() => mockRepo.fetchAssets(
        zoneId: any(named: 'zoneId'),
        divisionId: any(named: 'divisionId'),
        depotId: any(named: 'depotId'),
        stationId: any(named: 'stationId'),
      )).thenAnswer(
        (_) async => const AssetPage(assets: testAssets, truncated: false),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assetRepositoryProvider.overrideWithValue(mockRepo),
            authControllerProvider.overrideWith(
              () => FakeAuthenticatedController(
                fakeSession(permissions: const ['assets.view']),
              ),
            ),
          ],
          child: const MaterialApp(
            home: AssetListScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Asset Registry'), findsOneWidget);
      expect(find.text('VRI-STN-CLS-MAIN-001'), findsOneWidget);
      expect(find.text('Main Panel'), findsOneWidget);
      expect(find.byKey(const Key('action_scan_qr')), findsOneWidget);
    });

    testWidgets('AssetDetailScreen renders technical details without the complaint log button', (tester) async {
      when(() => mockRepo.fetchAssetById(42)).thenAnswer((_) async => testAssets[0]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assetRepositoryProvider.overrideWithValue(mockRepo),
            authControllerProvider.overrideWith(
              () => FakeAuthenticatedController(
                fakeSession(
                  permissions: const ['assets.view', 'complaints.create'],
                ),
              ),
            ),
          ],
          child: const MaterialApp(
            home: AssetDetailScreen(assetId: 42),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Title is the asset code, not its category or internal id.
      expect(
          find.descendant(
              of: find.byType(AppBar),
              matching: find.text(testAssets[0].uniqueId)),
          findsOneWidget);
      expect(find.text('Main Panel'), findsOneWidget);
      expect(find.text('SUNTRON'), findsOneWidget);
      // "Log Complaint for Asset" was removed — creating a complaint now
      // lives only in the Complaints module's own list screen.
      expect(find.byKey(const Key('action_log_asset_complaint')), findsNothing);
    });

    Future<void> pumpMaintenanceStatus(
        WidgetTester tester, Map<String, dynamic> pm) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      when(() => mockRepo.fetchAssetById(42))
          .thenAnswer((_) async => testAssets[0]);
      when(() => mockRepo.fetchMaintenanceSummary(42)).thenAnswer(
          (_) async => AssetMaintenanceSummary.fromJson({'pm_calendar': pm}));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assetRepositoryProvider.overrideWithValue(mockRepo),
            authControllerProvider.overrideWith(
              () => FakeAuthenticatedController(
                fakeSession(permissions: const ['assets.view']),
              ),
            ),
          ],
          child: const MaterialApp(home: AssetDetailScreen(assetId: 42)),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('AssetDetailScreen names the calendar and its occurrences',
        (tester) async {
      await pumpMaintenanceStatus(tester, const {
        'active': true,
        'calendar': 'ASSET',
        'category': 'CLS Panels',
        'configured': true,
        'current': {
          'schedule_type': 'QUARTERLY',
          'planned_month': '2026-12',
          'due_date': '2026-12-17',
          'status': 'OVERDUE',
          'days_overdue': 11,
          'work_order_number': 'VRI-202612-0071',
        },
        'next_planned': {
          'schedule_type': 'MONTHLY',
          'planned_month': '2027-01',
          'due_date': '2027-01-01',
        },
      });

      expect(find.text('Asset (CLS Panels)'), findsOneWidget);
      expect(find.textContaining('Quarterly, December 2026'), findsOneWidget);
      expect(find.textContaining('Overdue 11 days'), findsOneWidget);
      expect(find.textContaining('Job Work VRI-202612-0071'), findsOneWidget);
      expect(find.text('Last completed'), findsOneWidget);
      expect(find.textContaining('Monthly, January 2027'), findsOneWidget);
    });

    testWidgets('AssetDetailScreen shows Configuration pending',
        (tester) async {
      await pumpMaintenanceStatus(tester, const {
        'active': true,
        'calendar': 'ASSET',
        'configured': false,
      });

      expect(find.text('Configuration pending'), findsOneWidget);
      expect(find.text('Next planned'), findsNothing);
    });

    testWidgets('AssetDetailScreen is unchanged without an active calendar',
        (tester) async {
      await pumpMaintenanceStatus(tester, const {'active': false});

      expect(find.text('Calendar'), findsNothing);
      expect(find.text('Monthly Schedule'), findsOneWidget);
    });

    testWidgets('AssetDetailScreen falls back to the asset id while loading',
        (tester) async {
      final completer = Completer<Asset>();
      when(() => mockRepo.fetchAssetById(42)).thenAnswer((_) => completer.future);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assetRepositoryProvider.overrideWithValue(mockRepo),
            authControllerProvider.overrideWith(
              () => FakeAuthenticatedController(
                fakeSession(permissions: const ['assets.view']),
              ),
            ),
          ],
          child: const MaterialApp(
            home: AssetDetailScreen(assetId: 42),
          ),
        ),
      );
      // No pumpAndSettle: the fetch is still pending, so there is no asset code
      // to title the screen with yet.
      await tester.pump();

      expect(find.text('Asset #42'), findsOneWidget);

      completer.complete(testAssets[0]);
      await tester.pumpAndSettle();
      expect(
          find.descendant(
              of: find.byType(AppBar),
              matching: find.text(testAssets[0].uniqueId)),
          findsOneWidget);
    });
  });
}
