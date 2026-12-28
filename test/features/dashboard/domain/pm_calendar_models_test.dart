import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/core/utils/pm_status.dart';
import 'package:gssms_mobile/features/assets/domain/models/asset_maintenance_summary.dart';
import 'package:gssms_mobile/features/dashboard/domain/models/dashboard_models.dart';

Map<String, dynamic> _row(int? id, String due, [Map<String, dynamic>? extra]) =>
    {'id': id, 'master_name': 'M$id', 'due_date': due, ...?extra};

void main() {
  group('attention', () {
    test('an old response parses as before', () {
      final summary = AttentionSummary.fromJson({
        'overdue': [_row(1, '2026-12-01')],
        'due_within_7d': [_row(3, '2026-12-31'), _row(2, '2026-12-29')],
      });
      expect(summary.overdue.single.id, 1);
      expect(summary.overdue.single.calendarStatus, isNull);
      expect(summary.next7Days.map((i) => i.id), [3, 2]);
      expect(summary.generationPending, isEmpty);
      expect(summary.plannedWithin7d, isEmpty);
      expect(summary.notInCalendar, isEmpty);
    });

    test('calendar lists parse, unraised ids stay null, dates merge', () {
      final summary = AttentionSummary.fromJson({
        'pm_calendar_active': true,
        'due_within_7d': [_row(2, '2026-12-31')],
        'planned_within_7d': [
          _row(null, '2026-12-29', {
            'calendar_status': 'PLANNED',
            'schedule_type': 'HALF_YEARLY',
            'checklist_assigned': false,
          }),
        ],
        'generation_pending': [_row(null, '2026-12-25')],
        'not_in_calendar': [_row(9, '2026-12-20')],
      });
      expect(summary.next7Days.map((i) => i.id), [null, 2]);
      expect(summary.next7Days.first.scheduleType, 'HALF_YEARLY');
      expect(summary.next7Days.first.checklistAssigned, isFalse);
      expect(summary.generationPending.single.id, isNull);
      expect(summary.notInCalendar.single.id, 9);
      expect(summary.overdue, isEmpty);
    });

    test('null lists and an inactive flag add nothing', () {
      expect(
        AttentionSummary.fromJson(const {
          'pm_calendar_active': true,
          'generation_pending': null,
        }),
        const AttentionSummary(),
      );
      expect(
        AttentionSummary.fromJson({
          'pm_calendar_active': false,
          'generation_pending': [_row(null, '2026-12-25')],
        }),
        const AttentionSummary(),
      );
    });
  });

  group('asset pm_calendar', () {
    PmCalendarSummary? parse(Object? pm) =>
        AssetMaintenanceSummary.fromJson({'pm_calendar': pm}).pmCalendar;

    test('absent, null or inactive is ignored', () {
      expect(AssetMaintenanceSummary.fromJson(const {}).pmCalendar, isNull);
      expect(parse(null), isNull);
      expect(parse(const {'active': false}), isNull);
    });

    test('parses entries and tolerates nulls and unknown values', () {
      final pm = parse(const {
        'active': true,
        'calendar': 'ASSET',
        'category': 'CLS Panels',
        'configured': true,
        'current': {
          'schedule_type': 'QUARTERLY',
          'planned_month': '2026-12',
          'due_date': '2026-12-17',
          'status': 'SOMETHING_NEW',
          'days_overdue': '11',
          'work_order_number': 'VRI-202612-0071',
        },
        'last_completed': null,
      })!;
      expect(pm.current!.dueDate, DateTime(2026, 12, 17));
      expect(pm.current!.daysOverdue, 11);
      expect(pm.current!.status, 'SOMETHING_NEW');
      expect(pm.lastCompleted, isNull);
      expect(pm.nextPlanned, isNull);
    });
  });

  test('status, type and month labels', () {
    expect(pmStatusLabel('WAITING'), 'Waiting for earlier job');
    expect(pmStatusLabel('not_in_calendar'), 'Not in calendar');
    expect(pmStatusLabel('SOMETHING_NEW'), 'Something new');
    expect(pmStatusLabel(null), 'Unknown');
    expect(pmTypeLabel('HALF_YEARLY'), 'Half-Yearly');
    expect(pmTypeLabel('MONTHLY'), 'Monthly');
    expect(pmMonthLabel('2026-12'), 'December 2026');
    expect(pmMonthLabel('soon'), 'soon');
    expect(pmMonthLabel(null), '');
  });
}
