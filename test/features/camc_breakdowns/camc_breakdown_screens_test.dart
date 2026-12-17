import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:gssms_mobile/core/database/local_cache_service.dart';
import 'package:gssms_mobile/core/network/dio_client.dart';
import 'package:gssms_mobile/core/sync/sync_manager.dart';
import 'package:gssms_mobile/features/auth/domain/models/user_session.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_controller.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_state.dart';
import 'package:gssms_mobile/features/camc_breakdowns/domain/models/camc_breakdown.dart';
import 'package:gssms_mobile/features/camc_breakdowns/presentation/screens/camc_breakdown_detail_screen.dart';
import 'package:gssms_mobile/features/camc_breakdowns/presentation/screens/camc_breakdown_list_screen.dart';
import 'package:gssms_mobile/features/home/presentation/screens/home_screen.dart';

import 'camc_test_support.dart';

class _FakeAuth extends AuthController {
  _FakeAuth(this._s);
  final UserSession _s;
  @override
  AuthState build() => Authenticated(_s);
}

Widget _app(Dio dio, Widget home, {UserSession? session}) => ProviderScope(
      overrides: [
        authenticatedDioProvider.overrideWithValue(dio),
        localCacheServiceProvider.overrideWithValue(InMemoryLocalCacheService()),
        if (session != null)
          authControllerProvider.overrideWith(() => _FakeAuth(session)),
      ],
      child: MaterialApp(home: home),
    );

void main() {
  testWidgets('list shows empty state', (tester) async {
    final dio = dioWith(ScriptedAdapter((_) => (status: 200, body: <Object>[])));
    await tester.pumpWidget(_app(dio, const CamcBreakdownListScreen()));
    await tester.pumpAndSettle();
    expect(find.text('No CAMC breakdowns need your attention'), findsOneWidget);
  });

  testWidgets('list shows cards with New and Acknowledged chips', (tester) async {
    final dio = dioWith(ScriptedAdapter((_) => (
          status: 200,
          body: [
            camcJson(id: 1),
            camcJson(id: 2, acknowledged: true, byMe: true, byName: 'Me', at: '2026-12-01T06:00:00Z'),
          ]
        )));
    await tester.pumpWidget(_app(dio, const CamcBreakdownListScreen()));
    await tester.pumpAndSettle();
    expect(find.text('BD-001'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('Acknowledged'), findsOneWidget);
    expect(find.text('MAS - LIFT-1'), findsNWidgets(2));
  });

  testWidgets('list shows offline message with retry', (tester) async {
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost:8000'))
      ..httpClientAdapter = _Offline();
    await tester.pumpWidget(_app(dio, const CamcBreakdownListScreen()));
    await tester.pumpAndSettle();
    expect(find.textContaining("You're offline"), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('detail acknowledge flow: confirm then success', (tester) async {
    final a = ScriptedAdapter((o) => o.method == 'GET'
        ? (status: 200, body: [camcJson()])
        : (
            status: 200,
            body: camcJson(
                acknowledged: true, byMe: true, byName: 'Me', at: '2026-12-01T06:00:00Z')
          ));
    await tester.pumpWidget(_app(
        dioWith(a),
        CamcBreakdownDetailScreen(breakdown: CamcBreakdown.fromJson(camcJson()))));
    await tester.tap(find.byKey(const Key('camc_acknowledge_button')));
    await tester.pumpAndSettle();
    expect(find.text('Acknowledge breakdown?'), findsOneWidget);
    // Cancel does not post.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(a.calls.where((c) => c.startsWith('POST')), isEmpty);

    await tester.tap(find.byKey(const Key('camc_acknowledge_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Acknowledge').last);
    await tester.pumpAndSettle();
    expect(a.calls.where((c) => c.startsWith('POST')).length, 1);
    expect(find.textContaining('Acknowledged by you at'), findsOneWidget);
    final btn = tester.widget<FilledButton>(find.byKey(const Key('camc_acknowledge_button')));
    expect(btn.onPressed, isNull);
  });

  testWidgets('detail shows already acknowledged by someone else', (tester) async {
    final a = ScriptedAdapter((o) => o.method == 'GET'
        ? (status: 200, body: [camcJson()])
        : (
            status: 409,
            body: {
              'code': 'CAMC_CALL_ALREADY_ACKNOWLEDGED',
              'detail': 'x',
              'acknowledged_by_name': 'Ravi',
              'acknowledged_at': '2026-12-01T06:00:00Z',
            }
          ));
    await tester.pumpWidget(_app(
        dioWith(a),
        CamcBreakdownDetailScreen(breakdown: CamcBreakdown.fromJson(camcJson()))));
    await tester.tap(find.byKey(const Key('camc_acknowledge_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Acknowledge').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Already acknowledged by Ravi'), findsOneWidget);
  });

  testWidgets('detail pops back on 404 after acknowledge', (tester) async {
    final a = ScriptedAdapter((o) => o.method == 'GET'
        ? (status: 200, body: [camcJson()])
        : (status: 404, body: {'code': 'CAMC_BREAKDOWN_NOT_FOUND', 'detail': 'x'}));
    await tester.pumpWidget(_app(dioWith(a), const CamcBreakdownListScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('BD-007'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('camc_acknowledge_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Acknowledge').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('camc_acknowledge_button')), findsNothing);
    expect(find.textContaining('no longer available'), findsOneWidget);
    expect(find.text('No CAMC breakdowns need your attention'), findsOneWidget);
  });

  group('home attention card', () {
    Future<void> pumpHome(WidgetTester tester, UserSession s, ScriptedAdapter a) async {
      await tester.pumpWidget(_app(dioWith(a), HomeScreen(session: s), session: s));
      await tester.pumpAndSettle();
    }

    testWidgets('shown for contract staff with N > 0', (tester) async {
      final a = ScriptedAdapter((o) => o.path.contains('my-camc')
          ? (status: 200, body: [camcJson(id: 1), camcJson(id: 2)])
          : (status: 200, body: {'count': 0, 'results': <Object>[]}));
      await pumpHome(tester, camcSession(contract: true), a);
      expect(find.text('2 CAMC breakdowns to acknowledge'), findsOneWidget);
    });

    testWidgets('hidden when zero or on error', (tester) async {
      await pumpHome(
          tester,
          camcSession(contract: true),
          ScriptedAdapter((o) => o.path.contains('my-camc')
              ? (status: 200, body: <Object>[])
              : (status: 200, body: {'count': 0, 'results': <Object>[]})));
      expect(find.byKey(const Key('home_camc_attention_card')), findsNothing);
      await pumpHome(
          tester,
          camcSession(contract: true),
          ScriptedAdapter((o) => o.path.contains('my-camc')
              ? (status: 500, body: {'detail': 'boom'})
              : (status: 200, body: {'count': 0, 'results': <Object>[]})));
      expect(find.byKey(const Key('home_camc_attention_card')), findsNothing);
    });

    testWidgets('never requested or shown for non-contract users', (tester) async {
      final a = ScriptedAdapter((o) => o.path.contains('my-camc')
          ? (status: 200, body: [camcJson()])
          : (status: 200, body: {'count': 0, 'results': <Object>[]}));
      await pumpHome(tester, camcSession(contract: false), a);
      expect(find.byKey(const Key('home_camc_attention_card')), findsNothing);
      expect(a.calls.where((c) => c.contains('my-camc')), isEmpty);
    });
  });
}

class _Offline implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<dynamic>? s, Future<void>? c) {
    throw DioException(requestOptions: o, type: DioExceptionType.connectionError);
  }

  @override
  void close({bool force = false}) {}
}
