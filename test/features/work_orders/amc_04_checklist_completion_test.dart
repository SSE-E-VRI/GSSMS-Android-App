import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/core/database/local_cache_service.dart';
import 'package:gssms_mobile/core/network/dio_client.dart';
import 'package:gssms_mobile/core/sync/sync_manager.dart';
import 'package:gssms_mobile/features/auth/data/auth_repository.dart';
import 'package:gssms_mobile/features/auth/domain/models/auth_role.dart';
import 'package:gssms_mobile/features/auth/domain/models/org_scope.dart';
import 'package:gssms_mobile/features/auth/domain/models/user_session.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_state.dart';
import 'package:gssms_mobile/features/work_orders/presentation/screens/checklist_screen.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockAuthRepository extends Mock implements IAuthRepository {}

class _FakeAuthController extends AuthController {
  _FakeAuthController(this._initial);
  final AuthState _initial;
  @override
  AuthState build() => _initial;
}

class _RecordedCall {
  _RecordedCall(this.method, this.path, this.data);
  final String method;
  final String path;
  final dynamic data;
}

class _ScenarioAdapter implements HttpClientAdapter {
  _ScenarioAdapter({
    required this.workOrderContext,
    this.completeResponses = const [],
  });

  final Map<String, dynamic> workOrderContext;
  final List<({int status, Map<String, dynamic> body})> completeResponses;
  final List<_RecordedCall> calls = [];
  int _completeAttempt = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(_RecordedCall(options.method, options.path, options.data));

    if (options.path == '/api/v1/maintenance/records/55/' &&
        options.method == 'GET') {
      return _json({
        'id': 55,
        'work_order': 77,
        'work_order_status': 'IN_PROGRESS',
        'station': 10,
        'station_name': 'MAS',
        'status': 'PENDING',
        'work_order_context': workOrderContext,
        'lines': [
          {
            'id': 101,
            'item_name': 'Track Relay',
            'inspection_point': 'Coil Check',
            'value_type': 'TEXT',
            'recorded_value': 'ok',
            'status': 'OK',
            'required': true,
            'checked_out': true,
            'excluded': false,
          }
        ],
      });
    }
    if (options.path == '/api/v1/maintenance/records/55/complete/' &&
        options.method == 'POST') {
      final idx = _completeAttempt++;
      if (idx < completeResponses.length) {
        final resp = completeResponses[idx];
        return _json(resp.body, status: resp.status);
      }
      return _json({'status': 'completed'});
    }
    return _json({'detail': 'unexpected ${options.method} ${options.path}'},
        status: 404);
  }

  ResponseBody _json(Map<String, dynamic> body, {int status = 200}) {
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

UserSession _session({required bool isContractStaff}) => UserSession(
      accessToken: 'tok',
      userId: 13,
      username: isContractStaff ? 'cs_tech' : 'dept_tech',
      firstName: 'Test',
      lastName: 'User',
      primaryRole: AuthRole.maintenanceStaff,
      roles: const [AuthRole.maintenanceStaff],
      permissions: const ['maintenance.view', 'maintenance.edit'],
      scope: const OrgScope(level: OrgScopeLevel.depot),
      isContractStaff: isContractStaff,
    );

Future<void> _openCompletionSheet(
  WidgetTester tester, {
  required bool isContractStaff,
  required _ScenarioAdapter adapter,
  required IAuthRepository authRepo,
}) async {
  final dio = Dio(BaseOptions(baseUrl: 'http://localhost:8000'))
    ..httpClientAdapter = adapter;
  final session = _session(isContractStaff: isContractStaff);
  when(() => authRepo.currentSession).thenReturn(session);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        localCacheServiceProvider
            .overrideWithValue(InMemoryLocalCacheService()),
        authRepositoryProvider.overrideWithValue(authRepo),
        authControllerProvider
            .overrideWith(() => _FakeAuthController(Authenticated(session))),
        authenticatedDioProvider.overrideWithValue(dio),
      ],
      child: const MaterialApp(
        home: ChecklistFormScreen(recordId: 55),
      ),
    ),
  );
  await tester.pumpAndSettle();

  await tester.tap(find.byKey(const Key('complete_checklist_button')));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('completion_confirm_button')), findsOneWidget);
}

Future<void> _tapConfirm(WidgetTester tester) async {
  final btn = find.byKey(const Key('completion_confirm_button'));
  await tester.ensureVisible(btn);
  await tester.tap(btn);
  await tester.pumpAndSettle();
}

void main() {
  late _MockAuthRepository mockRepo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    mockRepo = _MockAuthRepository();
  });

  const scopedOptions = [
    {'id': 11, 'code': 'A-FIX', 'description': 'Electrical fault'},
    {'id': 12, 'code': 'B-MECH', 'description': 'Mechanical wear'},
  ];

  group('AMC-04 checklist completion failure details', () {
    testWidgets(
        'HIGH non-PREVENTIVE AMC job with both fields missing uses scoped options, blocks incomplete input, and sends both fields',
        (tester) async {
      final adapter = _ScenarioAdapter(
        workOrderContext: {
          'work_order_id': 77,
          'type': 'CORRECTIVE',
          'asset_criticality': 'HIGH',
          'status': 'IN_PROGRESS',
          'failure_code': null,
          'restored_time': null,
          'failure_code_options': scopedOptions,
        },
      );

      await _openCompletionSheet(
        tester,
        isContractStaff: true,
        adapter: adapter,
        authRepo: mockRepo,
      );

      expect(
        find.byKey(const Key('completion_failure_details_section')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('failure_code_dropdown')), findsOneWidget);
      expect(find.byKey(const Key('restored_time_picker')), findsOneWidget);

      // No catalog or work-order PATCH requests.
      expect(
        adapter.calls.where((c) => c.path.contains('failure-codes')),
        isEmpty,
      );

      await tester.enterText(
        find.byKey(const Key('completion_remarks_field')),
        'Replaced faulty relay and tested',
      );

      // Incomplete: neither failure code nor restored time selected.
      await _tapConfirm(tester);
      expect(find.text('Select a failure code.'), findsOneWidget);
      expect(
        adapter.calls.where((c) => c.path.endsWith('/complete/')),
        isEmpty,
      );

      // Select failure code from scoped options, still missing restored time.
      final dropdown = find.byKey(const Key('failure_code_dropdown'));
      await tester.ensureVisible(dropdown);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('A-FIX: Electrical fault').last);
      await tester.pumpAndSettle();

      await _tapConfirm(tester);
      expect(find.text('Select restored date & time.'), findsOneWidget);
      expect(
        adapter.calls.where((c) => c.path.endsWith('/complete/')),
        isEmpty,
      );

      // Set restored time and submit.
      final nowBtn = find.byKey(const Key('set_to_now_button'));
      await tester.ensureVisible(nowBtn);
      await tester.tap(nowBtn);
      await tester.pumpAndSettle();

      await _tapConfirm(tester);

      final completes = adapter.calls
          .where((c) => c.method == 'POST' && c.path.endsWith('/complete/'))
          .toList();
      expect(completes, hasLength(1));
      final payload = Map<String, dynamic>.from(completes.single.data as Map);
      expect(payload['failure_code'], 11);
      expect(payload['restored_time'], isA<String>());
      expect(DateTime.parse(payload['restored_time'] as String).isUtc, isTrue);

      expect(
        adapter.calls.where((c) => c.path.contains('failure-codes')),
        isEmpty,
      );
      expect(
        adapter.calls.where(
            (c) => c.method == 'PATCH' && c.path.contains('work-orders')),
        isEmpty,
      );
    });

    testWidgets(
        'when failure_code already exists, only restored_time is shown and sent',
        (tester) async {
      final adapter = _ScenarioAdapter(
        workOrderContext: {
          'work_order_id': 77,
          'type': 'CORRECTIVE',
          'asset_criticality': 'CRITICAL',
          'status': 'IN_PROGRESS',
          'failure_code': 11,
          'restored_time': null,
          'failure_code_options': scopedOptions,
        },
      );

      await _openCompletionSheet(
        tester,
        isContractStaff: true,
        adapter: adapter,
        authRepo: mockRepo,
      );

      expect(find.byKey(const Key('failure_code_dropdown')), findsNothing);
      expect(find.byKey(const Key('restored_time_picker')), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('completion_remarks_field')),
        'Restored equipment to normal service',
      );
      final nowBtn = find.byKey(const Key('set_to_now_button'));
      await tester.ensureVisible(nowBtn);
      await tester.tap(nowBtn);
      await tester.pumpAndSettle();

      await _tapConfirm(tester);

      final completes = adapter.calls
          .where((c) => c.method == 'POST' && c.path.endsWith('/complete/'))
          .toList();
      expect(completes, hasLength(1));
      final payload = Map<String, dynamic>.from(completes.single.data as Map);
      expect(payload.containsKey('failure_code'), isFalse);
      expect(payload['restored_time'], isA<String>());
    });

    testWidgets(
        'when restored_time already exists, only failure_code is shown and sent',
        (tester) async {
      final adapter = _ScenarioAdapter(
        workOrderContext: {
          'work_order_id': 77,
          'type': 'BREAKDOWN',
          'asset_criticality': 'HIGH',
          'status': 'IN_PROGRESS',
          'failure_code': null,
          'restored_time': '2026-11-30T08:00:00Z',
          'failure_code_options': scopedOptions,
        },
      );

      await _openCompletionSheet(
        tester,
        isContractStaff: true,
        adapter: adapter,
        authRepo: mockRepo,
      );

      expect(find.byKey(const Key('failure_code_dropdown')), findsOneWidget);
      expect(find.byKey(const Key('restored_time_picker')), findsNothing);

      await tester.enterText(
        find.byKey(const Key('completion_remarks_field')),
        'Classified failure code on completion',
      );
      final dropdown = find.byKey(const Key('failure_code_dropdown'));
      await tester.ensureVisible(dropdown);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('B-MECH: Mechanical wear').last);
      await tester.pumpAndSettle();

      await _tapConfirm(tester);

      final completes = adapter.calls
          .where((c) => c.method == 'POST' && c.path.endsWith('/complete/'))
          .toList();
      expect(completes, hasLength(1));
      final payload = Map<String, dynamic>.from(completes.single.data as Map);
      expect(payload['failure_code'], 12);
      expect(payload.containsKey('restored_time'), isFalse);
    });

    testWidgets(
        'when both failure_code and restored_time already exist, neither is shown or sent',
        (tester) async {
      final adapter = _ScenarioAdapter(
        workOrderContext: {
          'work_order_id': 77,
          'type': 'CORRECTIVE',
          'asset_criticality': 'CRITICAL',
          'status': 'IN_PROGRESS',
          'failure_code': 11,
          'restored_time': '2026-11-30T08:00:00Z',
          'failure_code_options': scopedOptions,
        },
      );

      await _openCompletionSheet(
        tester,
        isContractStaff: true,
        adapter: adapter,
        authRepo: mockRepo,
      );

      expect(
        find.byKey(const Key('completion_failure_details_section')),
        findsNothing,
      );

      await tester.enterText(
        find.byKey(const Key('completion_remarks_field')),
        'Both ISO fields already present on WO',
      );
      await _tapConfirm(tester);

      final completes = adapter.calls
          .where((c) => c.method == 'POST' && c.path.endsWith('/complete/'))
          .toList();
      expect(completes, hasLength(1));
      final payload = Map<String, dynamic>.from(completes.single.data as Map);
      expect(payload.containsKey('failure_code'), isFalse);
      expect(payload.containsKey('restored_time'), isFalse);
    });

    testWidgets(
        'empty failure_code_options when code is required shows feedback and blocks submit',
        (tester) async {
      final adapter = _ScenarioAdapter(
        workOrderContext: {
          'work_order_id': 77,
          'type': 'CORRECTIVE',
          'asset_criticality': 'HIGH',
          'status': 'IN_PROGRESS',
          'failure_code': null,
          'restored_time': null,
          'failure_code_options': const [],
        },
      );

      await _openCompletionSheet(
        tester,
        isContractStaff: true,
        adapter: adapter,
        authRepo: mockRepo,
      );

      expect(
        find.byKey(const Key('completion_failure_codes_unavailable')),
        findsOneWidget,
      );
      final btn = tester.widget<FilledButton>(
        find.byKey(const Key('completion_confirm_button')),
      );
      expect(btn.onPressed, isNull);
      expect(
        adapter.calls.where((c) => c.path.contains('failure-codes')),
        isEmpty,
      );
    });

    testWidgets(
        'server INVALID_FAILURE_CODE keeps sheet and input intact for retry without duplicate calls',
        (tester) async {
      final adapter = _ScenarioAdapter(
        workOrderContext: {
          'work_order_id': 77,
          'type': 'CORRECTIVE',
          'asset_criticality': 'HIGH',
          'status': 'IN_PROGRESS',
          'failure_code': null,
          'restored_time': null,
          'failure_code_options': scopedOptions,
        },
        completeResponses: const [
          (
            status: 400,
            body: {
              'code': 'INVALID_FAILURE_CODE',
              'detail': 'Select an active failure code.',
            },
          ),
          (status: 200, body: {'status': 'completed'}),
        ],
      );

      await _openCompletionSheet(
        tester,
        isContractStaff: true,
        adapter: adapter,
        authRepo: mockRepo,
      );

      await tester.enterText(
        find.byKey(const Key('completion_remarks_field')),
        'Retry flow preserves all entered inputs',
      );
      final dropdown = find.byKey(const Key('failure_code_dropdown'));
      await tester.ensureVisible(dropdown);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('A-FIX: Electrical fault').last);
      await tester.pumpAndSettle();

      final nowBtn = find.byKey(const Key('set_to_now_button'));
      await tester.ensureVisible(nowBtn);
      await tester.tap(nowBtn);
      await tester.pumpAndSettle();

      // First attempt fails with 400 INVALID_FAILURE_CODE.
      await _tapConfirm(tester);

      expect(find.byKey(const Key('completion_confirm_button')), findsOneWidget);
      expect(find.byKey(const Key('completion_server_error')), findsOneWidget);
      expect(find.textContaining('Select an active failure code.'),
          findsWidgets);

      // Switch to second code and retry.
      await tester.ensureVisible(dropdown);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('B-MECH: Mechanical wear').last);
      await tester.pumpAndSettle();

      await _tapConfirm(tester);

      final completes = adapter.calls
          .where((c) => c.method == 'POST' && c.path.endsWith('/complete/'))
          .toList();
      expect(completes, hasLength(2));
      expect((completes[0].data as Map)['failure_code'], 11);
      expect((completes[1].data as Map)['failure_code'], 12);
      expect(
        adapter.calls.where((c) => c.method == 'PATCH'),
        isEmpty,
      );
    });

    testWidgets('missing checklist photo is explained and remarks survive',
        (tester) async {
      const message = 'This Job Work needs Before and After photo evidence '
          'on its checklist; missing: After photo.';
      final adapter = _ScenarioAdapter(
        workOrderContext: {
          'work_order_id': 77,
          'type': 'CORRECTIVE',
          'asset_criticality': 'LOW',
          'status': 'IN_PROGRESS',
        },
        completeResponses: const [
          (status: 400, body: {'error': message}),
        ],
      );
      await _openCompletionSheet(
        tester,
        isContractStaff: true,
        adapter: adapter,
        authRepo: mockRepo,
      );
      final notes = find.byKey(const Key('completion_remarks_field'));
      await tester.enterText(notes, 'Repaired the switch');
      await _tapConfirm(tester);
      expect(find.byKey(const Key('completion_server_error')), findsOneWidget);
      expect(find.textContaining('missing: After photo.'), findsWidgets);
      await _tapConfirm(tester);
      final attempts = adapter.calls
          .where((c) => c.method == 'POST' && c.path.endsWith('/complete/'))
          .map((c) => (c.data as Map)['remarks'])
          .toList();
      expect(attempts, hasLength(2));
      expect(attempts.first, contains('Repaired the switch'));
      expect(attempts.last, attempts.first);
    });

    testWidgets(
        'control: CRITICAL PREVENTIVE AMC job omits failure details section and completes',
        (tester) async {
      final adapter = _ScenarioAdapter(
        workOrderContext: {
          'work_order_id': 77,
          'type': 'PREVENTIVE',
          'asset_criticality': 'CRITICAL',
          'status': 'IN_PROGRESS',
          'failure_code': null,
          'restored_time': null,
        },
      );

      await _openCompletionSheet(
        tester,
        isContractStaff: true,
        adapter: adapter,
        authRepo: mockRepo,
      );

      expect(
        find.byKey(const Key('completion_failure_details_section')),
        findsNothing,
      );

      await tester.enterText(
        find.byKey(const Key('completion_remarks_field')),
        'Routine preventive maintenance done',
      );
      await _tapConfirm(tester);

      final completes = adapter.calls
          .where((c) => c.method == 'POST' && c.path.endsWith('/complete/'))
          .toList();
      expect(completes, hasLength(1));
      final payload = Map<String, dynamic>.from(completes.single.data as Map);
      expect(payload.containsKey('failure_code'), isFalse);
      expect(payload.containsKey('restored_time'), isFalse);
    });

    testWidgets(
        'control: non-critical (MEDIUM) CORRECTIVE AMC job omits failure details section and completes',
        (tester) async {
      final adapter = _ScenarioAdapter(
        workOrderContext: {
          'work_order_id': 77,
          'type': 'CORRECTIVE',
          'asset_criticality': 'MEDIUM',
          'status': 'IN_PROGRESS',
          'failure_code': null,
          'restored_time': null,
        },
      );

      await _openCompletionSheet(
        tester,
        isContractStaff: true,
        adapter: adapter,
        authRepo: mockRepo,
      );

      expect(
        find.byKey(const Key('completion_failure_details_section')),
        findsNothing,
      );

      await tester.enterText(
        find.byKey(const Key('completion_remarks_field')),
        'Medium criticality repair completed',
      );
      await _tapConfirm(tester);

      final completes = adapter.calls
          .where((c) => c.method == 'POST' && c.path.endsWith('/complete/'))
          .toList();
      expect(completes, hasLength(1));
      final payload = Map<String, dynamic>.from(completes.single.data as Map);
      expect(payload.containsKey('failure_code'), isFalse);
      expect(payload.containsKey('restored_time'), isFalse);
    });

    testWidgets(
        'control: departmental (cs=false) HIGH CORRECTIVE job keeps existing completion flow',
        (tester) async {
      final adapter = _ScenarioAdapter(
        workOrderContext: {
          'work_order_id': 77,
          'type': 'CORRECTIVE',
          'asset_criticality': 'HIGH',
          'status': 'IN_PROGRESS',
          'failure_code': null,
          'restored_time': null,
        },
      );

      await _openCompletionSheet(
        tester,
        isContractStaff: false,
        adapter: adapter,
        authRepo: mockRepo,
      );

      expect(
        find.byKey(const Key('completion_failure_details_section')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('completion_other_staff_field')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const Key('completion_remarks_field')),
        'Departmental completion control test',
      );
      await _tapConfirm(tester);

      final completes = adapter.calls
          .where((c) => c.method == 'POST' && c.path.endsWith('/complete/'))
          .toList();
      expect(completes, hasLength(1));
      final payload = Map<String, dynamic>.from(completes.single.data as Map);
      expect(payload.containsKey('failure_code'), isFalse);
      expect(payload.containsKey('restored_time'), isFalse);
    });
  });
}
