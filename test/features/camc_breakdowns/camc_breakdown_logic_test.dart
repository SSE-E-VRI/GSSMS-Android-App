import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/core/auth/session_cleanup.dart';
import 'package:gssms_mobile/core/network/dio_client.dart';
import 'package:gssms_mobile/features/auth/domain/rbac.dart';
import 'package:gssms_mobile/features/camc_breakdowns/data/camc_breakdown_repository.dart';
import 'package:gssms_mobile/features/camc_breakdowns/domain/models/camc_breakdown.dart';
import 'package:gssms_mobile/features/camc_breakdowns/presentation/controllers/camc_breakdown_controllers.dart';

import 'camc_test_support.dart';

CamcBreakdownRepository _repo(({int status, Object body}) Function(RequestOptions) h) =>
    CamcBreakdownRepository(dioWith(ScriptedAdapter(h)));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('fromJson parses fields and tolerates nulls', () {
    final b = CamcBreakdown.fromJson(camcJson());
    expect(b.id, 7);
    expect(b.breakdownRef, 'BD-007');
    expect(b.assetMicroLocation, isNull);
    expect(b.arrivedAt, isNull);
    expect(b.intimatedAt, DateTime.utc(2026, 12, 1, 5));
    expect(b.acknowledged, isFalse);
    final minimal = CamcBreakdown.fromJson({'id': 1, 'breakdown_ref': 'X'});
    expect(minimal.title, isNull);
    expect(minimal.acknowledgedByMe, isFalse);
    final acked = CamcBreakdown.fromJson(camcJson(
        acknowledged: true, byMe: true, byName: 'Ravi', at: '2026-12-01T06:00:00Z'));
    expect(acked.acknowledgedByName, 'Ravi');
    expect(acked.acknowledgedAt, isNotNull);
  });

  test('list parses a plain array and acknowledge posts without body', () async {
    final a = ScriptedAdapter((o) => o.method == 'GET'
        ? (status: 200, body: [camcJson()])
        : (status: 200, body: camcJson(acknowledged: true, byMe: true)));
    final repo = CamcBreakdownRepository(dioWith(a));
    expect((await repo.list()).single.id, 7);
    final updated = await repo.acknowledge(7);
    expect(updated.acknowledgedByMe, isTrue);
    expect(a.calls, [
      'GET /api/v1/contracts/my-camc-breakdowns/',
      'POST /api/v1/contracts/my-camc-breakdowns/7/acknowledge/',
    ]);
  });

  test('409 already acknowledged carries who and when', () async {
    final repo = _repo((_) => (
          status: 409,
          body: {
            'code': 'CAMC_CALL_ALREADY_ACKNOWLEDGED',
            'detail': 'x',
            'acknowledged_by_name': 'Ravi',
            'acknowledged_at': '2026-12-01T06:00:00Z',
          }
        ));
    final e = await repo.acknowledge(7).then<CamcBreakdownException>(
        (_) => fail('should throw'),
        onError: (Object e) => e as CamcBreakdownException);
    expect(e.failure, CamcFailure.alreadyAcknowledged);
    expect(e.message, contains('Already acknowledged by Ravi'));
    expect(e.acknowledgedByName, 'Ravi');
  });

  test('error codes map to plain messages', () {
    DioException dioErr(int status, Map<String, Object?> body) => DioException(
          requestOptions: RequestOptions(path: '/x'),
          response: Response(
              requestOptions: RequestOptions(path: '/x'),
              statusCode: status,
              data: body),
          type: DioExceptionType.badResponse,
        );
    expect(mapCamcError(dioErr(404, {'code': 'CAMC_BREAKDOWN_NOT_FOUND'})).failure,
        CamcFailure.notFound);
    expect(mapCamcError(dioErr(409, {'code': 'CAMC_CALL_RESTORED'})).message,
        contains('restored'));
    expect(mapCamcError(dioErr(409, {'code': 'FIRM_INACTIVE'})).message,
        contains('firm is not active'));
    expect(mapCamcError(dioErr(409, {'code': 'CONCURRENT_UPDATE'})).message,
        contains('try again'));
    expect(mapCamcError(dioErr(403, {'code': 'CONTRACT_STAFF_ONLY'})).message,
        contains('only available to contract staff'));
    final offline = mapCamcError(DioException(
        requestOptions: RequestOptions(path: '/x'),
        type: DioExceptionType.connectionError));
    expect(offline.failure, CamcFailure.offline);
    expect(offline.message, kCamcOfflineMessage);
  });

  test('camcBreakdowns destination is for contract staff only', () {
    final cs = camcSession(contract: true);
    final dept = camcSession(contract: false);
    expect(canAccessDestination(cs, AppDestination.camcBreakdowns), isTrue);
    expect(canAccessDestination(dept, AppDestination.camcBreakdowns), isFalse);
    expect(canAccessDestination(null, AppDestination.camcBreakdowns), isFalse);
  });

  test('session cleanup drops the cached CAMC list', () async {
    var loads = 0;
    final adapter = ScriptedAdapter((_) {
      loads++;
      return (status: 200, body: [camcJson(id: loads)]);
    });
    final probe = Provider<Ref>((ref) => ref);
    final container = ProviderContainer(overrides: [
      authenticatedDioProvider.overrideWithValue(dioWith(adapter)),
    ]);
    addTearDown(container.dispose);

    expect((await container.read(camcBreakdownListProvider.future)).single.id, 1);
    await clearOperationalSession(container.read(probe));
    // After cleanup the next reader gets a fresh fetch, not the old list.
    expect((await container.read(camcBreakdownListProvider.future)).single.id, 2);
  });

  test('unacknowledged count ignores acknowledged rows', () async {
    final adapter = ScriptedAdapter((_) => (status: 200, body: [
          camcJson(id: 1),
          camcJson(id: 2, acknowledged: true, byName: 'X', at: '2026-12-01T06:00:00Z'),
          camcJson(id: 3),
        ]));
    final container = ProviderContainer(overrides: [
      authenticatedDioProvider.overrideWithValue(dioWith(adapter)),
    ]);
    addTearDown(container.dispose);

    expect(container.read(camcUnacknowledgedCountProvider), isNull);
    await container.read(camcBreakdownListProvider.future);
    expect(container.read(camcUnacknowledgedCountProvider), 2);
  });
}
