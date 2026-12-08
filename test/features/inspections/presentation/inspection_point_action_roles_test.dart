import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/core/theme/app_theme.dart';
import 'package:gssms_mobile/features/auth/domain/models/auth_role.dart';
import 'package:gssms_mobile/features/auth/domain/models/org_scope.dart';
import 'package:gssms_mobile/features/auth/domain/models/user_session.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_state.dart';
import 'package:gssms_mobile/features/inspections/data/inspection_repository.dart';
import 'package:gssms_mobile/features/inspections/domain/models/inspection.dart';
import 'package:gssms_mobile/features/inspections/domain/models/inspection_point.dart';
import 'package:gssms_mobile/features/inspections/presentation/controllers/inspection_controllers.dart';
import 'package:gssms_mobile/features/inspections/presentation/screens/inspection_detail_screen.dart';
import 'package:mocktail/mocktail.dart';

class _MockRepo extends Mock implements IInspectionRepository {}

class _FakeAuth extends AuthController {
  _FakeAuth(this._s);
  final UserSession _s;
  @override
  AuthState build() => Authenticated(_s);
}

UserSession _session(AuthRole role, {int? depotId = 10}) => UserSession(
      accessToken: 't',
      username: 'u',
      primaryRole: role,
      roles: [role],
      permissions: const ['inspections.view', 'inspections.edit'],
      depotId: depotId,
      scope: const OrgScope(level: OrgScopeLevel.depot),
    );

const _point = InspectionPoint(
  id: 5,
  inspectionId: 8,
  pointNumber: 1,
  observation: 'Loose clamp',
);

const _inspection = Inspection(
  id: 8,
  title: 'Monthly',
  status: InspectionStatus.open,
  depotId: 10,
  points: [_point],
);

Future<void> _pump(WidgetTester tester, UserSession s) async {
  final repo = _MockRepo();
  when(() => repo.fetchInspectionById(8)).thenAnswer((_) async => _inspection);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      inspectionRepositoryProvider.overrideWithValue(repo),
      authControllerProvider.overrideWith(() => _FakeAuth(s)),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: const InspectionDetailScreen(inspection: _inspection),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
      find.byKey(const Key('inspection_point_card_5')), 200);
}

void main() {
  testWidgets('DEPOT_INCHARGE in the inspection depot sees point actions',
      (tester) async {
    await _pump(tester, _session(AuthRole.depotIncharge));
    expect(find.byKey(const Key('dispose_point_5')), findsOneWidget);
  });

  testWidgets('DIV_ADMIN does not see operator point actions (server 403s)',
      (tester) async {
    await _pump(tester, _session(AuthRole.divAdmin));
    expect(find.byKey(const Key('dispose_point_5')), findsNothing);
    expect(find.byKey(const Key('resolve_point_5')), findsNothing);
  });

  testWidgets('DEPOT_INCHARGE of another depot does not see point actions',
      (tester) async {
    await _pump(tester, _session(AuthRole.depotIncharge, depotId: 99));
    expect(find.byKey(const Key('dispose_point_5')), findsNothing);
  });

  test('escalation roles mirror the server set', () {
    expect(canEscalateInspectionPoint(_session(AuthRole.depotIncharge)), isTrue);
    expect(canEscalateInspectionPoint(_session(AuthRole.divAdmin)), isTrue);
    expect(canEscalateInspectionPoint(_session(AuthRole.superAdmin)), isTrue);
    expect(canEscalateInspectionPoint(_session(AuthRole.depotUser)), isFalse);
    expect(canEscalateInspectionPoint(_session(AuthRole.zrAdmin)), isFalse);
    expect(canEscalateInspectionPoint(_session(AuthRole.divHqUser)), isFalse);
  });
}
