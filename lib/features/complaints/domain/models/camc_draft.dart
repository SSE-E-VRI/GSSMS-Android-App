import 'package:gssms_mobile/features/complaints/domain/models/complaint.dart';

/// Edit local times, preserving untouched timestamps (including seconds).
class CamcDraft {
  CamcDraft(this.original)
      : notified = original?.notifiedAt,
        arrived = original?.arrivedAt,
        restored = original?.restoredAt,
        mode = original?.mode ?? '',
        number = original?.number ?? '';

  final CamcCall? original;
  DateTime? notified, arrived, restored;
  String mode, number;
  String reason = '';

  Map<String, dynamic> get changes => {
        if (notified != original?.notifiedAt)
          'intimated_at': notified?.toUtc().toIso8601String(),
        if (arrived != original?.arrivedAt)
          'arrived_at': arrived?.toUtc().toIso8601String(),
        if (restored != original?.restoredAt)
          'restored_at': restored?.toUtc().toIso8601String(),
        if (mode != (original?.mode ?? '')) 'intimation_mode': mode,
        if (number.trim() != (original?.number ?? '').trim())
          'contractor_complaint_number': number.trim(),
      };

  bool get correcting {
    final before = original;
    if (before == null) return false;
    final keys = changes.keys;
    return (keys.contains('intimated_at') && before.notifiedAt != null) ||
        (keys.contains('arrived_at') && before.arrivedAt != null) ||
        (keys.contains('restored_at') && before.restoredAt != null) ||
        (keys.contains('intimation_mode') && (before.mode ?? '').isNotEmpty) ||
        (keys.contains('contractor_complaint_number') &&
            (before.number ?? '').isNotEmpty);
  }

  Map<String, dynamic> get payload => {
        ...changes,
        if (correcting) 'reason': reason.trim(),
      };

  String? validate(DateTime now) {
    if (changes.isEmpty) return 'Enter a call detail before saving.';
    if ([notified, arrived, restored]
        .whereType<DateTime>()
        .any((v) => v.isAfter(now))) {
      return 'Call times cannot be in the future.';
    }
    final ack = original?.acknowledgedAt;
    if (ack != null && (notified == null || notified!.isAfter(ack))) {
      return 'Notification must be at or before acknowledgement.';
    }
    if (arrived != null && (notified == null || arrived!.isBefore(notified!))) {
      return 'Record notification at or before arrival.';
    }
    if (restored != null && (arrived == null || restored!.isBefore(arrived!))) {
      return 'Record arrival at or before restoration.';
    }
    if (original?.hasOpenPause == true &&
        changes.containsKey('restored_at') &&
        restored != null) {
      return 'End the open pause before recording restoration.';
    }
    if (correcting && reason.trim().length < 10) {
      return 'Explain the correction in at least 10 characters.';
    }
    return null;
  }
}
