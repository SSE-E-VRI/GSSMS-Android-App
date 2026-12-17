import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/core/database/local_cache_service.dart';
import 'package:gssms_mobile/core/sync/outbox_command.dart';
import 'package:gssms_mobile/core/sync/sync_manager.dart';
import 'package:gssms_mobile/features/work_orders/data/evidence_service.dart';
import 'package:gssms_mobile/features/work_orders/data/work_order_api_service.dart';
import 'package:gssms_mobile/features/work_orders/domain/models/work_order.dart';
import 'package:gssms_mobile/features/work_orders/presentation/controllers/work_order_controllers.dart';
import 'package:mocktail/mocktail.dart';

class MockApi extends Mock implements WorkOrderApiService {}

class MockEvidence extends Mock implements EvidenceService {}

class _CaptureAdapter implements HttpClientAdapter {
  _CaptureAdapter(this.status);
  final int status;
  RequestOptions? last;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    last = options;
    return ResponseBody.fromString(jsonEncode({'id': 7, 'client_uuid': 'x'}),
        status,
        headers: {
          Headers.contentTypeHeader: ['application/json']
        });
  }

  @override
  void close({bool force = false}) {}
}

DioException _http(int code, [dynamic data]) {
  final ro = RequestOptions(path: '/');
  return DioException(
    requestOptions: ro,
    response: Response(requestOptions: ro, statusCode: code, data: data),
    type: DioExceptionType.badResponse,
  );
}

void main() {
  late ILocalCacheService cache;
  late MockApi api;
  late ProviderContainer container;

  setUp(() {
    cache = InMemoryLocalCacheService();
    api = MockApi();
    container = ProviderContainer(overrides: [
      localCacheServiceProvider.overrideWithValue(cache),
      workOrderApiServiceProvider.overrideWithValue(api),
      evidenceServiceProvider.overrideWithValue(MockEvidence()),
    ]);
  });
  tearDown(() => container.dispose());

  test('attachment replay resends the same client_uuid stored in the payload',
      () async {
    const uuid = '11111111-2222-4333-8444-555555555555';
    final seen = <String?>[];
    var calls = 0;
    when(() => api.uploadLineAttachment(
          any(),
          lineId: any(named: 'lineId'),
          kind: any(named: 'kind'),
          imagePath: any(named: 'imagePath'),
          capturedAt: any(named: 'capturedAt'),
          source: any(named: 'source'),
          latitude: any(named: 'latitude'),
          longitude: any(named: 'longitude'),
          locationAccuracyM: any(named: 'locationAccuracyM'),
          locationRecordedAt: any(named: 'locationRecordedAt'),
          clientUuid: any(named: 'clientUuid'),
          idempotencyKey: any(named: 'idempotencyKey'),
        )).thenAnswer((inv) async {
      seen.add(inv.namedArguments[#clientUuid] as String?);
      calls++;
      if (calls == 1) {
        throw DioException(
            requestOptions: RequestOptions(path: '/'),
            type: DioExceptionType.receiveTimeout);
      }
      return {'id': 1};
    });
    await cache.saveOutboxCommands([
      OutboxCommand(
        idempotencyKey: 'a1',
        type: OutboxCommandType.uploadLineAttachment,
        entityId: 10,
        payload: const {
          'line_id': 5,
          'kind': 'BEFORE',
          'file_path': '/x.jpg',
          'client_uuid': uuid,
        },
        createdAt: DateTime.now(),
      )
    ]);
    final sm = container.read(syncManagerProvider.notifier);
    await sm.drainOutbox();
    await sm.drainOutbox();
    expect(seen, [uuid, uuid]);
  });

  test('api service sends client_uuid as a form field; 200 duplicate is success',
      () async {
    final dir = Directory.systemTemp.createTempSync('att');
    final f = File('${dir.path}/p.jpg')..writeAsBytesSync([1, 2, 3]);
    final dio = Dio();
    final adapter = _CaptureAdapter(200);
    dio.httpClientAdapter = adapter;
    final svc = WorkOrderApiService(dio);
    final res = await svc.uploadLineAttachment(1,
        lineId: 2,
        kind: 'BEFORE',
        imagePath: f.path,
        clientUuid: 'abc-uuid');
    expect(res['id'], 7);
    final form = adapter.last!.data as FormData;
    expect(form.fields.any((e) => e.key == 'client_uuid' && e.value == 'abc-uuid'),
        isTrue);
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('replayed transition 400 with target already reached is SYNCED',
      () async {
    when(() => api.changeStatus(any(),
        status: any(named: 'status'),
        remarks: any(named: 'remarks'),
        checklist: any(named: 'checklist'),
        evidence: any(named: 'evidence'),
        deviceCompletedAt: any(named: 'deviceCompletedAt'),
        idempotencyKey: any(named: 'idempotencyKey'))).thenThrow(
        _http(400, {'error': 'Invalid transition'}));
    when(() => api.getWorkOrder(3)).thenAnswer((_) async => const WorkOrder(
        id: 3,
        status: WorkOrderStatus.techCompleted,
        type: WorkOrderType.preventive,
        title: 't'));
    await cache.saveOutboxCommands([
      OutboxCommand(
        idempotencyKey: 't1',
        type: OutboxCommandType.transitionStatus,
        entityId: 3,
        payload: const {'status': 'TECH_COMPLETED'},
        createdAt: DateTime.now(),
      )
    ]);
    await container.read(syncManagerProvider.notifier).drainOutbox();
    expect(await cache.getOutboxCommands(), isEmpty);
  });

  test('transition 400 with a different current status stays FAILED', () async {
    when(() => api.changeStatus(any(),
        status: any(named: 'status'),
        remarks: any(named: 'remarks'),
        checklist: any(named: 'checklist'),
        evidence: any(named: 'evidence'),
        deviceCompletedAt: any(named: 'deviceCompletedAt'),
        idempotencyKey: any(named: 'idempotencyKey'))).thenThrow(
        _http(400, {'error': 'Invalid transition'}));
    when(() => api.getWorkOrder(3)).thenAnswer((_) async => const WorkOrder(
        id: 3,
        status: WorkOrderStatus.assigned,
        type: WorkOrderType.preventive,
        title: 't'));
    await cache.saveOutboxCommands([
      OutboxCommand(
        idempotencyKey: 't1',
        type: OutboxCommandType.transitionStatus,
        entityId: 3,
        payload: const {'status': 'TECH_COMPLETED'},
        createdAt: DateTime.now(),
      )
    ]);
    await container.read(syncManagerProvider.notifier).drainOutbox();
    final rem = await cache.getOutboxCommands();
    expect(rem.single.status, OutboxCommandStatus.failed);
  });
}
