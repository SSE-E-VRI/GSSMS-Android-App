import 'package:intl/intl.dart';

/// Labels for the Maintenance Calendar's PM status codes, as the web shows
/// them. A code this build does not know is made readable instead of failing,
/// so a newer server cannot break the screen.
String pmStatusLabel(String? status) {
  const labels = {
    'OVERDUE': 'Overdue',
    'COMPLETED': 'Completed',
    'COMPLETED_LATE': 'Completed late',
    'SKIPPED': 'Skipped',
    'IN_PROGRESS': 'In progress',
    'DUE': 'Due',
    'MISSED': 'Missed',
    'WAITING': 'Waiting for earlier job',
    'GENERATION_PENDING': 'Generation pending',
    'PLANNED': 'Planned',
    'CONFIGURATION_PENDING': 'Configuration pending',
    'NOT_IN_CALENDAR': 'Not in calendar',
  };
  return labels[status?.trim().toUpperCase()] ?? _readable(status);
}

/// `HALF_YEARLY` -> `Half-Yearly`.
String pmTypeLabel(String? type) => type?.trim().toUpperCase() == 'HALF_YEARLY'
    ? 'Half-Yearly'
    : _readable(type);

/// `2026-12` -> `December 2026`; anything else is returned unchanged.
String pmMonthLabel(String? month) {
  final match = RegExp(r'^(\d{4})-(\d{2})').firstMatch(month ?? '');
  final number = int.tryParse(match?.group(2) ?? '') ?? 0;
  if (number < 1 || number > 12) return month ?? '';
  return DateFormat('MMMM yyyy')
      .format(DateTime(int.parse(match!.group(1)!), number));
}

String _readable(String? code) {
  final text = (code ?? '').trim().replaceAll('_', ' ').toLowerCase();
  if (text.isEmpty) return 'Unknown';
  return text[0].toUpperCase() + text.substring(1);
}
