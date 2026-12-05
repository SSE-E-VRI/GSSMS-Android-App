import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/core/network/dio_client.dart';
import 'package:gssms_mobile/features/camc_breakdowns/data/camc_breakdown_repository.dart';
import 'package:gssms_mobile/features/camc_breakdowns/presentation/screens/camc_breakdown_by_id_screen.dart';
import 'package:gssms_mobile/features/camc_breakdowns/presentation/screens/camc_breakdown_detail_screen.dart';

import 'camc_test_support.dart';

Widget _app(ScriptedAdapter a, int id) => ProviderScope(
      overrides: [authenticatedDioProvider.overrideWithValue(dioWith(a))],
      child: MaterialApp(home: CamcBreakdownByIdScreen(callId: id)),
    );

void main() {
  testWidgets('success replaces itself with the detail screen', (tester) async {
    final a = ScriptedAdapter((_) => (status: 200, body: camcJson(id: 7)));
    await tester.pumpWidget(_app(a, 7));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(CamcBreakdownDetailScreen), findsOneWidget);
    expect(find.byType(CamcBreakdownByIdScreen), findsNothing);
    expect(find.text('BD-007'), findsWidgets);
  });

  testWidgets('404 shows the not-found message with a back button',
      (tester) async {
    final a = ScriptedAdapter(
        (_) => (status: 404, body: {'code': 'CAMC_BREAKDOWN_NOT_FOUND'}));
    await tester.pumpWidget(_app(a, 99));
    await tester.pumpAndSettle();
    expect(find.text(kCamcNotFoundMessage), findsOneWidget);
    expect(find.text('Back'), findsOneWidget);
  });
}
