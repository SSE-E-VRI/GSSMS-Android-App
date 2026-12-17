import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/features/complaints/domain/models/camc_draft.dart';
import 'package:gssms_mobile/features/complaints/domain/models/complaint.dart';

void main() {
  final now = DateTime.utc(2026, 12, 10);
  final before = now.subtract(const Duration(hours: 1));
  test('CAMC enforces the time sequence and submits UTC', () {
    final draft = CamcDraft(null)..arrived = before;
    expect(draft.validate(now), isNotNull);
    draft.notified = now;
    expect(draft.validate(now), isNotNull);
    draft.notified = before.toLocal();
    draft.restored = now.add(const Duration(seconds: 10));
    expect(draft.validate(now), isNotNull);
    draft.restored = now;
    expect(draft.validate(now), isNull);
    expect(draft.payload['intimated_at'], before.toIso8601String());
  });
  test(
      'CAMC corrections require a reason and respect acknowledgements and pauses',
      () {
    final draft = CamcDraft(CamcCall.fromJson({
      'intimated_at': before.toIso8601String(),
      'acknowledged_at': before.toIso8601String(),
      'pauses': [
        {'cancelled': false, 'ended_at': null}
      ],
      'contractor_complaint_number': '123',
    }));
    draft.number = '456';
    expect(draft.validate(now), contains('10 characters'));
    draft.reason = 'Correcting the reference';
    expect(draft.validate(now), isNull);
    expect(draft.payload,
        {'contractor_complaint_number': '456', 'reason': draft.reason});
    draft.notified = now;
    expect(draft.validate(now), contains('acknowledgement'));
    draft.notified = draft.original!.notifiedAt;
    draft.arrived = now;
    draft.restored = now;
    expect(draft.validate(now), contains('pause'));
  });
}
