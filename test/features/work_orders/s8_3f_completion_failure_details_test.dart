import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/core/database/local_cache_service.dart';
import 'package:gssms_mobile/core/network/dio_client.dart';
import 'package:gssms_mobile/core/sync/sync_manager.dart';
import 'package:gssms_mobile/core/utils/gallery_permission.dart';
import 'package:gssms_mobile/features/auth/data/auth_repository.dart';
import 'package:gssms_mobile/features/auth/domain/models/auth_role.dart';
import 'package:gssms_mobile/features/auth/domain/models/org_scope.dart';
import 'package:gssms_mobile/features/auth/domain/models/user_session.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_state.dart';
import 'package:gssms_mobile/features/work_orders/data/evidence_service.dart';
import 'package:gssms_mobile/features/work_orders/presentation/screens/checklist_screen.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockAuthRepository extends Mock implements IAuthRepository {}

class _FakeGalleryPermissionService extends GalleryPermissionService {
  @override
  Future<bool> request(BuildContext context) async => true;
}

class _FakeEvidenceService extends EvidenceService {
  _FakeEvidenceService(this._file);
  final EvidenceFile _file;
  @override
  Future<EvidenceFile?> capture({
    required EvidenceKind kind,
    ImageSource source = ImageSource.camera,
    bool captureLocation = false,
    int imageQuality = 80,
    double maxWidth = 1600,
    double maxHeight = 1600,
  }) async =>
      _file;
}

class _Call {
  _Call(this.method, this.path, this.fields, this.json);
  final String method;
  final String path;
  final Map<String, String> fields;
  final Map<String, dynamic>? json;
}

/// Records every request and answers the record-detail GET plus the evidence
/// PATCH and completion POST. [completeResponses] is consumed in order: a
/// non-null entry becomes a 400 body, `null` is a successful completion.
class _Adapter implements HttpClientAdapter {
  _Adapter({
    required this.workOrderContext,
    this.completeErrorBodies = const [],
  });

  final Map<String, dynamic> workOrderContext;
  final List<Map<String, dynamic>> completeErrorBodies;
  final List<_Call> calls = [];

  int _completeAttempt = 0;

  static const recordPath = '/api/v1/maintenance/records/55/';
  static const completePath = '/api/v1/maintenance/records/55/complete/';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final fields = <String, String>{};
    Map<String, dynamic>? json;
    if (options.data is FormData) {
      final fd = options.data as FormData;
      for (final e in fd.fields) {
        fields[e.key] = e.value;
      }
    } else if (options.data is Map) {
      json = Map<String, dynamic>.from(options.data as Map);
    }
    calls.add(_Call(options.method, options.path, fields, json));

    if (options.path == recordPath && options.method == 'GET') {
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
    if (options.path == recordPath && options.method == 'PATCH') {
      return _json({'id': 55, 'status': 'PENDING'});
    }
    if (options.path == completePath && options.method == 'POST') {
      final index = _completeAttempt++;
      if (index < completeErrorBodies.length) {
        return _json(completeErrorBodies[index], status: 400);
      }
      return _json({'status': 'completed'});
    }
    return _json({'detail': 'unexpected ${options.path}'}, status: 404);
  }

  List<_Call> completes() =>
      calls.where((c) => c.method == 'POST' && c.path == completePath).toList();

  List<_Call> recordPatches() => calls
      .where((c) => c.method == 'PATCH' && c.path == recordPath)
      .toList();

  bool calledFailureCatalogue() =>
      calls.any((c) => c.path.contains('failure-codes'));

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

Map<String, dynamic> _ctx({
  String type = 'CORRECTIVE',
  String criticality = 'HIGH',
  int? failureCode,
  String? restoredTime,
  List<Map<String, dynamic>> options = const [
    {'id': 3, 'code': 'MECH-01', 'description': 'Bearing seizure'},
    {'id': 4, 'code': 'ELEC-02', 'description': 'Coil burnout'},
  ],
}) =>
    {
      'work_order_id': 77,
      'ticket_number': 'JO-77',
      'type': type,
      'execution_mode': 'CHECKLIST',
      'asset_id': 5,
      'asset_unique_id': 'AST-5',
      'asset_name': 'Track Relay',
      'asset_criticality': criticality,
      'status': 'IN_PROGRESS',
      'failure_code': failureCode,
      'restored_time': restoredTime,
      'failure_code_options': options,
    };

Future<void> _openSheet(
  WidgetTester tester, {
  required _Adapter adapter,
  required IAuthRepository authRepo,
  required bool isContractStaff,
  required EvidenceFile proofFile,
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
        authControllerProvider.overrideWith(
          () => _FakeAuthController(Authenticated(session)),
        ),
        authenticatedDioProvider.overrideWithValue(dio),
        galleryPermissionServiceProvider
            .overrideWithValue(_FakeGalleryPermissionService()),
        evidenceServiceProvider
            .overrideWithValue(_FakeEvidenceService(proofFile)),
      ],
      child: const MaterialApp(home: ChecklistFormScreen(recordId: 55)),
    ),
  );
  await tester.pumpAndSettle();

  await tester.tap(find.byKey(const Key('complete_checklist_button')));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('completion_confirm_button')), findsOneWidget);
}

/// `AuthController` is a Riverpod [Notifier], so the override factory has to be
/// created per registration.
class _FakeAuthController
    extends AuthController {
  _FakeAuthController(this._initial);
  final AuthState _initial;
  @override
  AuthState build() => _initial;
}

Future<void> _enterRemarks(WidgetTester tester) async {
  final field = find.byKey(const Key('completion_remarks_field'));
  await tester.ensureVisible(field);
  await tester.enterText(field, 'All checklist items verified');
  await tester.pumpAndSettle();
}

Future<void> _tapConfirm(WidgetTester tester) async {
  final button = find.byKey(const Key('completion_confirm_button'));
  await tester.ensureVisible(button);
  await tester.tap(button);
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
  }
  await tester.pumpAndSettle();
}

Future<void> _selectFailureCode(WidgetTester tester) async {
  final dropdown = find.byKey(const Key('failure_code_dropdown'));
  await tester.ensureVisible(dropdown);
  await tester.tap(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(find.text('MECH-01: Bearing seizure').last,
      warnIfMissed: false);
  await tester.pumpAndSettle();
}

Future<void> _tapSetToNow(WidgetTester tester) async {
  final button = find.byKey(const Key('set_to_now_button'));
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  late _MockAuthRepository authRepo;
  late File tempJpg;
  late EvidenceFile proofFile;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    authRepo = _MockAuthRepository();
    tempJpg = File('${Directory.systemTemp.path}/s8_3f_proof.jpg');
    await tempJpg.writeAsBytes([0xFF, 0xD8, 0xFF, 0xD9]);
    proofFile = EvidenceFile(
      path: tempJpg.path,
      kind: EvidenceKind.proof,
      sizeBytes: 4,
    );
  });

  tearDown(() async {
    if (await tempJpg.exists()) await tempJpg.delete();
  });

  group('S8-3f contract completion requires failure code + restored time', () {
    testWidgets(
        '(a) both missing: sheet asks for both, blocks incomplete submit, '
        'sends both from the scoped options without a catalogue request',
        (tester) async {
      final adapter = _Adapter(workOrderContext: _ctx());
      await _openSheet(
        tester,
        adapter: adapter,
        authRepo: authRepo,
        isContractStaff: true,
        proofFile: proofFile,
      );

      expect(
        find.byKey(const Key('completion_failure_details_section')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('failure_code_dropdown')), findsOneWidget);
      expect(find.byKey(const Key('restored_time_picker')), findsOneWidget);

      await _enterRemarks(tester);
      await _tapConfirm(tester);

      // Incomplete input must not reach the server.
      expect(adapter.completes(), isEmpty);
      expect(find.text('Select a failure code.'), findsOneWidget);

      await _selectFailureCode(tester);
      await _tapSetToNow(tester);
      await _tapConfirm(tester);

      final completes = adapter.completes();
      expect(completes, hasLength(1));
      final body = completes.single.json!;
      expect(body['failure_code'], 3);
      expect(body['restored_time'], isA<String>());
      expect(DateTime.tryParse(body['restored_time'] as String), isNotNull);

      // Contract-staff allow-list: no general failure-code catalogue call.
      expect(adapter.calledFailureCatalogue(), isFalse);
    });

    testWidgets(
        '(b) failure code already stored: only restored time is asked for and '
        'only restored_time is sent',
        (tester) async {
      final adapter = _Adapter(
        workOrderContext: _ctx(failureCode: 3),
      );
      await _openSheet(
        tester,
        adapter: adapter,
        authRepo: authRepo,
        isContractStaff: true,
        proofFile: proofFile,
      );

      expect(
        find.byKey(const Key('completion_failure_details_section')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('failure_code_dropdown')), findsNothing);
      expect(find.byKey(const Key('restored_time_picker')), findsOneWidget);

      await _enterRemarks(tester);
      await _tapSetToNow(tester);
      await _tapConfirm(tester);

      final completes = adapter.completes();
      expect(completes, hasLength(1));
      final body = completes.single.json!;
      expect(body.containsKey('failure_code'), isFalse);
      expect(body['restored_time'], isA<String>());
    });

    testWidgets(
        '(c) both already stored: no section is shown and neither field is sent',
        (tester) async {
      final adapter = _Adapter(
        workOrderContext: _ctx(
          failureCode: 3,
          restoredTime: '2026-11-01T10:30:00Z',
        ),
      );
      await _openSheet(
        tester,
        adapter: adapter,
        authRepo: authRepo,
        isContractStaff: true,
        proofFile: proofFile,
      );

      expect(
        find.byKey(const Key('completion_failure_details_section')),
        findsNothing,
      );

      await _enterRemarks(tester);
      await _tapConfirm(tester);

      final completes = adapter.completes();
      expect(completes, hasLength(1));
      final body = completes.single.json!;
      expect(body.containsKey('failure_code'), isFalse);
      expect(body.containsKey('restored_time'), isFalse);
    });

    testWidgets(
        '(d) no scoped options: the sheet explains it and refuses to submit',
        (tester) async {
      final adapter = _Adapter(workOrderContext: _ctx(options: const []));
      await _openSheet(
        tester,
        adapter: adapter,
        authRepo: authRepo,
        isContractStaff: true,
        proofFile: proofFile,
      );

      expect(
        find.byKey(const Key('completion_failure_codes_unavailable')),
        findsOneWidget,
      );
      expect(find.textContaining('No active failure codes'), findsWidgets);

      final confirm = tester.widget<FilledButton>(
        find.byKey(const Key('completion_confirm_button')),
      );
      expect(confirm.onPressed, isNull);
      expect(adapter.completes(), isEmpty);
      expect(adapter.calledFailureCatalogue(), isFalse);
    });

    testWidgets(
        '(e) backend field error is shown, input is kept, and the retry sends '
        'exactly one successful completion with no extra record write',
        (tester) async {
      final adapter = _Adapter(
        workOrderContext: _ctx(),
        completeErrorBodies: const [
          {'failure_code': ['Select an active failure code.']},
        ],
      );
      await _openSheet(
        tester,
        adapter: adapter,
        authRepo: authRepo,
        isContractStaff: true,
        proofFile: proofFile,
      );

      await _enterRemarks(tester);
      await _selectFailureCode(tester);
      await _tapSetToNow(tester);
      await _tapConfirm(tester);

      // First attempt reached the server and was rejected.
      expect(adapter.completes(), hasLength(1));
      expect(find.textContaining('Select an active failure code.'),
          findsWidgets);
      // The sheet stayed open with the chosen values intact.
      expect(find.byKey(const Key('completion_confirm_button')), findsOneWidget);

      await _tapConfirm(tester);

      expect(adapter.completes(), hasLength(2));
      final retry = adapter.completes().last.json!;
      expect(retry['failure_code'], 3);
      expect(retry['restored_time'], isA<String>());
      // No proof/remarks write was repeated by either attempt.
      expect(adapter.recordPatches(), isEmpty);
    });

    testWidgets('(f) CRITICAL PREVENTIVE job asks for neither field',
        (tester) async {
      final adapter = _Adapter(
        workOrderContext: _ctx(type: 'PREVENTIVE', criticality: 'CRITICAL'),
      );
      await _openSheet(
        tester,
        adapter: adapter,
        authRepo: authRepo,
        isContractStaff: true,
        proofFile: proofFile,
      );

      expect(
        find.byKey(const Key('completion_failure_details_section')),
        findsNothing,
      );

      await _enterRemarks(tester);
      await _tapConfirm(tester);

      final body = adapter.completes().single.json!;
      expect(body.containsKey('failure_code'), isFalse);
      expect(body.containsKey('restored_time'), isFalse);
    });

    testWidgets('(g) non-critical CORRECTIVE job asks for neither field',
        (tester) async {
      final adapter = _Adapter(
        workOrderContext: _ctx(type: 'CORRECTIVE', criticality: 'MEDIUM'),
      );
      await _openSheet(
        tester,
        adapter: adapter,
        authRepo: authRepo,
        isContractStaff: true,
        proofFile: proofFile,
      );

      expect(
        find.byKey(const Key('completion_failure_details_section')),
        findsNothing,
      );

      await _enterRemarks(tester);
      await _tapConfirm(tester);

      final body = adapter.completes().single.json!;
      expect(body.containsKey('failure_code'), isFalse);
      expect(body.containsKey('restored_time'), isFalse);
    });

    testWidgets(
        '(h) departmental completion on a CRITICAL job is unchanged: no section '
        'and no new fields',
        (tester) async {
      final adapter = _Adapter(
        workOrderContext: _ctx(type: 'CORRECTIVE', criticality: 'CRITICAL'),
      );
      await _openSheet(
        tester,
        adapter: adapter,
        authRepo: authRepo,
        isContractStaff: false,
        proofFile: proofFile,
      );

      expect(
        find.byKey(const Key('completion_failure_details_section')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('completion_other_staff_field')),
        findsOneWidget,
      );

      await _enterRemarks(tester);
      await _tapConfirm(tester);

      final body = adapter.completes().single.json!;
      expect(body.containsKey('failure_code'), isFalse);
      expect(body.containsKey('restored_time'), isFalse);
    });
  });
}
