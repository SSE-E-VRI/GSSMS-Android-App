import 'package:equatable/equatable.dart';
import 'package:gssms_mobile/core/utils/json_parsing.dart';

class AttentionItem extends Equatable {
  const AttentionItem({
    required this.id,
    required this.masterName,
    this.stationName,
    this.depotName,
    this.dueDate,
    this.daysOverdue,
    this.priority,
    // C1 asset scope: present only for asset occurrences; null for
    // station rows (and for cached payloads predating the backend keys).
    this.assetId,
    this.assetName,
    this.scheduleType,
    this.calendarStatus,
    this.checklistAssigned,
  });

  /// Null for work the calendar plans but that has not been raised yet; such
  /// a row has no schedule or Job Work to open.
  final int? id;
  final String masterName;
  final String? stationName;
  final String? depotName;
  final DateTime? dueDate;
  final int? daysOverdue;
  final String? priority;
  final int? assetId;
  final String? assetName;

  // Maintenance Calendar fields: null on servers without it.
  final String? scheduleType;
  final String? calendarStatus;
  final bool? checklistAssigned;

  factory AttentionItem.fromJson(Map<String, dynamic> json) {
    return AttentionItem(
      id: asJsonInt(json['id']),
      masterName: asJsonString(json['master_name']) ??
          asJsonString(json['name']) ??
          'Schedule Item',
      stationName: asJsonString(json['station_name']),
      depotName: asJsonString(json['depot_name']),
      dueDate:
          json['due_date'] != null ? asJsonDateTime(json['due_date']) : null,
      daysOverdue:
          asJsonInt(json['days_overdue']) ?? asJsonInt(json['days_pending']),
      priority: asJsonString(json['priority']),
      assetId: asJsonInt(json['asset_id']),
      assetName: asJsonString(json['asset_name']),
      scheduleType: asJsonNonBlankString(json['schedule_type']),
      calendarStatus: asJsonNonBlankString(json['calendar_status']),
      checklistAssigned: asJsonBool(json['checklist_assigned']),
    );
  }

  @override
  List<Object?> get props => [
        id,
        masterName,
        stationName,
        depotName,
        dueDate,
        daysOverdue,
        priority,
        assetId,
        assetName,
        scheduleType,
        calendarStatus,
        checklistAssigned,
      ];
}

class AttentionSummary extends Equatable {
  const AttentionSummary({
    this.overdue = const [],
    this.dueSoon = const [],
    this.upcoming = const [],
    this.generationPending = const [],
    this.plannedWithin7d = const [],
    this.notInCalendar = const [],
  });

  final List<AttentionItem> overdue;
  final List<AttentionItem> dueSoon;
  final List<AttentionItem> upcoming;

  /// Due but not raised. Never counted as overdue.
  final List<AttentionItem> generationPending;
  final List<AttentionItem> plannedWithin7d;

  /// Open jobs the calendar does not plan. Never counted as overdue.
  final List<AttentionItem> notInCalendar;

  /// Raised and not-yet-raised work due this week, earliest first.
  List<AttentionItem> get next7Days {
    if (plannedWithin7d.isEmpty) return dueSoon;
    final rows = [...dueSoon, ...plannedWithin7d];
    final order = List.generate(rows.length, (i) => i)
      ..sort((a, b) {
        final x = rows[a].dueDate;
        final y = rows[b].dueDate;
        final byDate = x == null
            ? (y == null ? 0 : 1)
            : (y == null ? -1 : x.compareTo(y));
        return byDate != 0 ? byDate : a.compareTo(b);
      });
    return [for (final i in order) rows[i]];
  }

  factory AttentionSummary.fromJson(Map<String, dynamic> json) {
    final rawOverdue = json['overdue'] as List<dynamic>? ?? const [];
    final rawDueSoon =
        (json['due_within_7d'] ?? json['due_soon']) as List<dynamic>? ??
            const [];
    final rawUpcoming = json['upcoming'] as List<dynamic>? ?? const [];
    final calendarActive = asJsonBool(json['pm_calendar_active']) ?? false;
    List<AttentionItem> calendarList(String key) {
      final raw = json[key];
      if (!calendarActive || raw is! List) return const [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(AttentionItem.fromJson)
          .toList();
    }

    return AttentionSummary(
      overdue: rawOverdue
          .whereType<Map<String, dynamic>>()
          .map(AttentionItem.fromJson)
          .toList(),
      dueSoon: rawDueSoon
          .whereType<Map<String, dynamic>>()
          .map(AttentionItem.fromJson)
          .toList(),
      upcoming: rawUpcoming
          .whereType<Map<String, dynamic>>()
          .map(AttentionItem.fromJson)
          .toList(),
      generationPending: calendarList('generation_pending'),
      plannedWithin7d: calendarList('planned_within_7d'),
      notInCalendar: calendarList('not_in_calendar'),
    );
  }

  @override
  List<Object?> get props => [
        overdue,
        dueSoon,
        upcoming,
        generationPending,
        plannedWithin7d,
        notInCalendar,
      ];
}

class WorkOrderStatusSegment extends Equatable {
  const WorkOrderStatusSegment({
    required this.label,
    required this.count,
    this.colorHex,
  });

  final String label;
  final int count;
  final String? colorHex;

  factory WorkOrderStatusSegment.fromJson(Map<String, dynamic> json) {
    return WorkOrderStatusSegment(
      label: asJsonString(json['label']) ??
          asJsonString(json['status']) ??
          'Unknown',
      count: asJsonInt(json['count']) ?? asJsonInt(json['total']) ?? 0,
      colorHex: asJsonString(json['color']),
    );
  }

  @override
  List<Object?> get props => [label, count, colorHex];
}

class MaintenanceTypeStat extends Equatable {
  const MaintenanceTypeStat({
    required this.label,
    required this.count,
    this.percentage = 0.0,
  });

  final String label;
  final int count;
  final double percentage;

  factory MaintenanceTypeStat.fromJson(Map<String, dynamic> json) {
    return MaintenanceTypeStat(
      label: asJsonString(json['label']) ??
          asJsonString(json['type']) ??
          'General',
      count: asJsonInt(json['count']) ?? 0,
      percentage: asJsonDouble(json['percentage']) ?? 0.0,
    );
  }

  @override
  List<Object?> get props => [label, count, percentage];
}

class DashboardStats extends Equatable {
  const DashboardStats({
    this.totalWorkOrders = 0,
    this.complianceRate = 0.0,
    this.pendingVerificationCount = 0,
    this.pendingTaskCount = 0,
    this.scheduledTaskCount,
    this.openComplaintCount = 0,
    this.inspectionCount = 0,
    this.statusSegments = const [],
    this.typeStats = const [],
  });

  final int totalWorkOrders;
  final double complianceRate;
  final int pendingVerificationCount;
  final int pendingTaskCount;

  /// Pending tasks excluding breakdown-backing rows. Absent on older servers,
  /// in which case [scheduledTasksDisplay] falls back to [pendingTaskCount].
  final int? scheduledTaskCount;
  final int openComplaintCount;
  final int inspectionCount;
  final List<WorkOrderStatusSegment> statusSegments;
  final List<MaintenanceTypeStat> typeStats;

  factory DashboardStats.fromJson(Map<String, dynamic> json) {
    final rawSegments = json['status_segments'] as List<dynamic>? ?? const [];
    final rawTypeStats = json['type_stats'] as List<dynamic>? ?? const [];

    return DashboardStats(
      totalWorkOrders: asJsonInt(json['total_work_orders']) ??
          asJsonInt(json['total_job_works']) ??
          0,
      complianceRate: asJsonDouble(json['compliance_rate']) ?? 0.0,
      pendingVerificationCount:
          asJsonInt(json['pending_verification_count']) ?? 0,
      pendingTaskCount: asJsonInt(json['pending_task_count']) ?? 0,
      scheduledTaskCount: asJsonInt(json['scheduled_task_count']),
      openComplaintCount: asJsonInt(json['open_complaint_count']) ?? 0,
      inspectionCount: asJsonInt(json['inspection_count']) ?? 0,
      statusSegments: rawSegments
          .whereType<Map<String, dynamic>>()
          .map(WorkOrderStatusSegment.fromJson)
          .toList(),
      typeStats: rawTypeStats
          .whereType<Map<String, dynamic>>()
          .map(MaintenanceTypeStat.fromJson)
          .toList(),
    );
  }

  int get scheduledTasksDisplay => scheduledTaskCount ?? pendingTaskCount;

  @override
  List<Object?> get props => [
        totalWorkOrders,
        complianceRate,
        pendingVerificationCount,
        pendingTaskCount,
        scheduledTaskCount,
        openComplaintCount,
        inspectionCount,
        statusSegments,
        typeStats,
      ];
}

enum PendingActionKind {
  verification('VERIFICATION', 'Verification'),
  assignment('ASSIGNMENT', 'Assignment'),
  complaint('COMPLAINT', 'Breakdown'),
  inspection('INSPECTION', 'Inspection'),
  task('TASK', 'Task'),
  unknown('UNKNOWN', 'Action');

  const PendingActionKind(this.code, this.displayName);
  final String code;
  final String displayName;

  static PendingActionKind fromString(String? code) {
    if (code == null) return PendingActionKind.unknown;
    final upper = code.trim().toUpperCase();
    for (final k in PendingActionKind.values) {
      if (k.code == upper) return k;
    }
    if (upper.contains('VERIFY')) return PendingActionKind.verification;
    if (upper.contains('ASSIGN')) return PendingActionKind.assignment;
    if (upper.contains('COMPLAINT')) return PendingActionKind.complaint;
    if (upper.contains('INSPECT')) return PendingActionKind.inspection;
    return PendingActionKind.unknown;
  }
}

/// One actionable row from `summary.pending_tasks`. The backend shape is not
/// contract-pinned, so every field is coerced with fallbacks and unknown
/// shapes degrade to a generic task row rather than crashing the dashboard.
class PendingAction extends Equatable {
  const PendingAction({
    required this.id,
    this.kind = PendingActionKind.unknown,
    required this.title,
    this.subtitle,
    this.workOrderId,
    this.complaintId,
    this.inspectionId,
    this.dueDate,
    this.isBreakdown = false,
  });

  final int id;
  final PendingActionKind kind;
  final String title;
  final String? subtitle;
  final int? workOrderId;
  final int? complaintId;
  final int? inspectionId;
  final DateTime? dueDate;

  /// Backing row of a breakdown (corrective) job, not a scheduled task.
  final bool isBreakdown;

  static int? _fkId(dynamic v) => v is Map ? asJsonInt(v['id']) : asJsonInt(v);

  factory PendingAction.fromJson(Map<String, dynamic> json) {
    // `summary.pending_tasks` rows are serialized MaintenanceSchedules
    // (maintenance_master_name / asset_name / station_name / due_date) plus
    // the linked active work order as `linked_work_order: {id, status}`.
    final linked = json['linked_work_order'];
    final linkedStatus =
        linked is Map ? asJsonString(linked['status'])?.toUpperCase() : null;
    final workOrderId = _fkId(json['work_order_id'] ??
        json['work_order'] ??
        json['wo_id'] ??
        linked);
    final station = asJsonString(json['station_name']);
    final asset = asJsonString(json['asset_name']);
    final place = <String>[
      if (asset != null && asset.isNotEmpty && asset != 'Unknown Asset') asset,
      if (station != null && station.isNotEmpty && station != asset) station,
    ];
    final explicitKind = asJsonString(
        json['kind'] ?? json['type'] ?? json['action'] ?? json['category']);
    var kind = PendingActionKind.fromString(explicitKind);
    if (kind == PendingActionKind.unknown) {
      if (linkedStatus == 'TECH_COMPLETED') {
        kind = PendingActionKind.verification;
      } else if (json.containsKey('maintenance_master_name') ||
          json.containsKey('template_name')) {
        kind = PendingActionKind.task;
      }
    }
    final complaintId = _fkId(json['complaint_id'] ?? json['complaint']);
    final inspectionId = _fkId(json['inspection_id'] ?? json['inspection']);
    return PendingAction(
      id: asJsonInt(json['id']) ??
          workOrderId ??
          complaintId ??
          inspectionId ??
          0,
      kind: kind,
      title: asJsonString(json['title'] ??
              json['maintenance_master_name'] ??
              json['template_name'] ??
              json['name'] ??
              json['label'] ??
              json['subject'] ??
              json['ticket_number'] ??
              json['work_order_number'] ??
              json['job_number'] ??
              json['wo_number'] ??
              json['number']) ??
          'Pending action',
      subtitle: asJsonString(json['subtitle'] ?? json['description']) ??
          (place.isNotEmpty ? place.join(' • ') : null) ??
          asJsonString(json['location'] ??
          json['station_name'] ??
          json['depot_name'] ??
          json['remarks']),
      workOrderId: workOrderId,
      complaintId: complaintId,
      inspectionId: inspectionId,
      dueDate: (json['due_date'] ?? json['next_due_date']) != null
          ? asJsonDateTime(json['due_date'] ?? json['next_due_date'])
          : (json['created_at'] != null
              ? asJsonDateTime(json['created_at'])
              : null),
      isBreakdown: asJsonBool(json['is_breakdown']) ?? false,
    );
  }

  @override
  List<Object?> get props => [
        id,
        kind,
        title,
        subtitle,
        workOrderId,
        complaintId,
        inspectionId,
        dueDate,
        isBreakdown,
      ];
}

class DashboardSummary extends Equatable {
  const DashboardSummary({
    required this.stats,
    this.pendingTasks = const [],
  });

  final DashboardStats stats;
  final List<PendingAction> pendingTasks;

  factory DashboardSummary.fromJson(Map<String, dynamic> json) {
    final rawStats = json['stats'] as Map<String, dynamic>? ?? json;
    final rawTasks = json['pending_tasks'] as List<dynamic>? ?? const [];
    return DashboardSummary(
      stats: DashboardStats.fromJson(rawStats),
      pendingTasks: rawTasks
          .whereType<Map>()
          .map((e) => PendingAction.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }

  @override
  List<Object?> get props => [stats, pendingTasks];
}
