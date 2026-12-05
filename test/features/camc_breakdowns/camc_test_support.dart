import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:gssms_mobile/features/auth/domain/models/auth_role.dart';
import 'package:gssms_mobile/features/auth/domain/models/org_scope.dart';
import 'package:gssms_mobile/features/auth/domain/models/user_session.dart';

Map<String, dynamic> camcJson({
  int id = 7,
  bool acknowledged = false,
  bool byMe = false,
  String? byName,
  String? at,
}) =>
    {
      'id': id,
      'breakdown_ref': 'BD-00$id',
      'title': 'Lift not working',
      'description': 'Stuck at floor 2',
      'station_name': 'MAS',
      'depot_name': 'D1',
      'division_name': 'CHENNAI',
      'asset_unique_id': 'LIFT-1',
      'asset_type_name': 'Lift',
      'asset_category_name': 'Lifts',
      'asset_micro_location': null,
      'failure_date': '2026-12-01',
      'failure_time': '10:30:00',
      'intimated_at': '2026-12-01T05:00:00Z',
      'intimation_mode': 'PHONE',
      'contractor_complaint_number': null,
      'arrived_at': null,
      'loa_number': null,
      'acknowledged': acknowledged,
      'acknowledged_at': at,
      'acknowledged_by_name': byName,
      'acknowledged_by_me': byMe,
    };

class ScriptedAdapter implements HttpClientAdapter {
  ScriptedAdapter(this.handler);
  final ({int status, Object body}) Function(RequestOptions) handler;
  final List<String> calls = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    calls.add('${options.method} ${options.path}');
    final r = handler(options);
    return ResponseBody.fromString(jsonEncode(r.body), r.status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

Dio dioWith(ScriptedAdapter a) =>
    Dio(BaseOptions(baseUrl: 'http://localhost:8000'))..httpClientAdapter = a;

UserSession camcSession({required bool contract}) => UserSession(
      accessToken: 't',
      userId: 5,
      username: 'u',
      firstName: 'A',
      lastName: 'B',
      primaryRole: AuthRole.maintenanceStaff,
      roles: const [AuthRole.maintenanceStaff],
      permissions: const ['maintenance.view'],
      scope: const OrgScope(level: OrgScopeLevel.depot),
      isContractStaff: contract,
    );
