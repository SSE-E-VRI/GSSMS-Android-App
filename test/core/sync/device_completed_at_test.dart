import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/core/database/local_cache_service.dart';
import 'package:gssms_mobile/core/sync/outbox_command.dart';
import 'package:gssms_mobile/core/sync/sync_manager.dart';
import 'package:gssms_mobile/features/work_orders/data/work_order_api_service.dart';
import 'package:gssms_mobile/features/work_orders/presentation/controllers/work_order_controllers.dart';
import 'package:mocktail/mocktail.dart';

class _MockApi extends Mock implements WorkOrderApiService {}

void main() {
  test('replayed TECH_COMPLETED transition forwards device_completed_at',
      () async {
    final cache = InMemoryLocalCacheService();
    final api = _MockApi();
    final container = ProviderContainer(overrides: [
      localCacheServiceProvider.overrideWithValue(cache),
      workOrderApiServiceProvider.overrideWithValue(api),
    ]);
    addTearDown(container.dispose);
    when(() => api.changeStatus(
          10,
          status: any(named: 'status'),
          remarks: any(named: 'remarks'),
          checklist: any(named: 'checklist'),
          evidence: any(named: 'evidence'),
          deviceCompletedAt: any(named: 'deviceCompletedAt'),
          idempotencyKey: any(named: 'idempotencyKey'),
        )).thenAnswer((_) async => throw StateError('stop'));

    await cache.saveOutboxCommands([
      OutboxCommand(
        idempotencyKey: 'k1',
        type: OutboxCommandType.transitionStatus,
        entityId: 10,
        payload: const {
          'status': 'TECH_COMPLETED',
          'device_completed_at': '2026-12-01T04:30:00.000Z',
        },
        createdAt: DateTime.now(),
      ),
    ]);
    await container.read(syncManagerProvider.notifier).drainOutbox();

    final captured = verify(() => api.changeStatus(
          10,
          status: any(named: 'status'),
          remarks: any(named: 'remarks'),
          checklist: any(named: 'checklist'),
          evidence: any(named: 'evidence'),
          deviceCompletedAt: captureAny(named: 'deviceCompletedAt'),
          idempotencyKey: any(named: 'idempotencyKey'),
        )).captured.single as DateTime?;
    expect(captured?.toUtc(), DateTime.utc(2026, 12, 1, 4, 30));
  });

  test('replayed completeRecord forwards device_completed_at', () async {
    final cache = InMemoryLocalCacheService();
    final api = _MockApi();
    final container = ProviderContainer(overrides: [
      localCacheServiceProvider.overrideWithValue(cache),
      workOrderApiServiceProvider.overrideWithValue(api),
    ]);
    addTearDown(container.dispose);
    when(() => api.completeRecord(
          7,
          technicianName: any(named: 'technicianName'),
          remarks: any(named: 'remarks'),
          supervisorName: any(named: 'supervisorName'),
          deviceCompletedAt: any(named: 'deviceCompletedAt'),
          idempotencyKey: any(named: 'idempotencyKey'),
        )).thenAnswer((_) async {});

    await cache.saveOutboxCommands([
      OutboxCommand(
        idempotencyKey: 'k2',
        type: OutboxCommandType.completeRecord,
        entityId: 7,
        payload: const {
          'technician_name': 'T',
          'remarks': 'long enough remarks',
          'device_completed_at': '2026-12-01T04:30:00.000Z',
        },
        createdAt: DateTime.now(),
      ),
    ]);
    await container.read(syncManagerProvider.notifier).drainOutbox();

    final captured = verify(() => api.completeRecord(
          7,
          technicianName: any(named: 'technicianName'),
          remarks: any(named: 'remarks'),
          supervisorName: any(named: 'supervisorName'),
          deviceCompletedAt: captureAny(named: 'deviceCompletedAt'),
          idempotencyKey: any(named: 'idempotencyKey'),
        )).captured.single as DateTime?;
    expect(captured?.toUtc(), DateTime.utc(2026, 12, 1, 4, 30));
  });
}
