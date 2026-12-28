import 'package:equatable/equatable.dart';
import 'package:gssms_mobile/core/utils/json_parsing.dart';

/// One cadence's Last Done / Next Due, as returned per key in
/// `schedule_type_summary` (`get_asset_maintenance_summary` on the backend).
class ScheduleCadenceStatus extends Equatable {
  const ScheduleCadenceStatus({this.lastDoneDate, this.nextDueDate});

  final DateTime? lastDoneDate;
  final DateTime? nextDueDate;

  factory ScheduleCadenceStatus.fromJson(Map<String, dynamic> json) {
    DateTime? parse(dynamic v) =>
        v == null ? null : asJsonDateTime(v);
    return ScheduleCadenceStatus(
      lastDoneDate: parse(json['last_done_date']),
      nextDueDate: parse(json['next_due_date']),
    );
  }

  @override
  List<Object?> get props => [lastDoneDate, nextDueDate];
}

/// One work order row from `open_work_orders`/`completed_work_orders`.
class AssetMaintenanceWorkOrder extends Equatable {
  const AssetMaintenanceWorkOrder({
    required this.id,
    required this.title,
    required this.status,
    this.ticketNumber,
    this.dueDate,
    this.scheduledDate,
  });

  final int id;
  final String title;
  final String status;
  final String? ticketNumber;
  final DateTime? dueDate;
  final DateTime? scheduledDate;

  factory AssetMaintenanceWorkOrder.fromJson(Map<String, dynamic> json) {
    DateTime? parse(dynamic v) =>
        v == null ? null : asJsonDateTime(v);
    return AssetMaintenanceWorkOrder(
      id: asJsonInt(json['id']) ?? 0,
      title: asJsonString(json['title']) ?? 'Job Work',
      status: asJsonString(json['status']) ?? 'UNKNOWN',
      ticketNumber: asJsonString(json['ticket_number']),
      dueDate: parse(json['due_date']),
      scheduledDate: parse(json['scheduled_date']),
    );
  }

  @override
  List<Object?> get props => [id, title, status, ticketNumber, dueDate, scheduledDate];
}

/// One occurrence inside [PmCalendarSummary]: current, last completed or next
/// planned. Each sends only the fields that apply to it.
class PmCalendarEntry extends Equatable {
  const PmCalendarEntry({
    this.scheduleType,
    this.plannedMonth,
    this.dueDate,
    this.completedOn,
    this.status,
    this.daysOverdue,
    this.workOrderNumber,
  });

  final String? scheduleType;

  /// `YYYY-MM`.
  final String? plannedMonth;
  final DateTime? dueDate;
  final DateTime? completedOn;
  final String? status;
  final int? daysOverdue;
  final String? workOrderNumber;

  static PmCalendarEntry? tryParse(dynamic json) {
    if (json is! Map) return null;
    return PmCalendarEntry(
      scheduleType: asJsonNonBlankString(json['schedule_type']),
      plannedMonth: asJsonNonBlankString(json['planned_month']),
      dueDate: asJsonDateTime(json['due_date']),
      completedOn: asJsonDateTime(json['completed_on']),
      status: asJsonNonBlankString(json['status']),
      daysOverdue: asJsonInt(json['days_overdue']),
      workOrderNumber: asJsonNonBlankString(json['work_order_number']),
    );
  }

  @override
  List<Object?> get props => [
        scheduleType,
        plannedMonth,
        dueDate,
        completedOn,
        status,
        daysOverdue,
        workOrderNumber,
      ];
}

/// The `pm_calendar` block. Only parsed while the server says it is active.
class PmCalendarSummary extends Equatable {
  const PmCalendarSummary({
    this.calendar,
    this.category,
    this.configured = true,
    this.current,
    this.lastCompleted,
    this.nextPlanned,
  });

  /// `STATION` or `ASSET`.
  final String? calendar;
  final String? category;
  final bool configured;
  final PmCalendarEntry? current;
  final PmCalendarEntry? lastCompleted;
  final PmCalendarEntry? nextPlanned;

  static PmCalendarSummary? tryParse(dynamic json) {
    if (json is! Map || asJsonBool(json['active']) != true) return null;
    return PmCalendarSummary(
      calendar: asJsonNonBlankString(json['calendar']),
      category: asJsonNonBlankString(json['category']),
      configured: asJsonBool(json['configured']) ?? true,
      current: PmCalendarEntry.tryParse(json['current']),
      lastCompleted: PmCalendarEntry.tryParse(json['last_completed']),
      nextPlanned: PmCalendarEntry.tryParse(json['next_planned']),
    );
  }

  @override
  List<Object?> get props =>
      [calendar, category, configured, current, lastCompleted, nextPlanned];
}

/// `GET /api/v1/assets/{id}/maintenance-summary/` — backs both web's
/// "Asset Maintenance Status" panel (via [scheduleTypeSummary]) and the
/// Maintenance tab (via [openWorkOrders]/[completedWorkOrders]).
class AssetMaintenanceSummary extends Equatable {
  const AssetMaintenanceSummary({
    this.nextDueDate,
    this.lastDoneDate,
    this.scheduleTypeSummary = const {},
    this.openWorkOrders = const [],
    this.completedWorkOrders = const [],
    this.pmCalendar,
  });

  final DateTime? nextDueDate;
  final DateTime? lastDoneDate;

  /// Keyed by MONTHLY/QUARTERLY/HALF_YEARLY/YEARLY — the four cadences
  /// `get_asset_maintenance_summary` breaks out (DAILY/WEEKLY are computed
  /// server-side too but not surfaced in this card, mirroring web).
  final Map<String, ScheduleCadenceStatus> scheduleTypeSummary;
  final List<AssetMaintenanceWorkOrder> openWorkOrders;
  final List<AssetMaintenanceWorkOrder> completedWorkOrders;

  /// Null on servers without the Maintenance Calendar, or before it applies.
  final PmCalendarSummary? pmCalendar;

  factory AssetMaintenanceSummary.fromJson(Map<String, dynamic> json) {
    DateTime? parse(dynamic v) =>
        v == null ? null : asJsonDateTime(v);
    final rawSummary = json['schedule_type_summary'];
    final summary = <String, ScheduleCadenceStatus>{};
    if (rawSummary is Map) {
      rawSummary.forEach((key, value) {
        if (value is Map) {
          summary[key.toString()] =
              ScheduleCadenceStatus.fromJson(Map<String, dynamic>.from(value));
        }
      });
    }
    List<AssetMaintenanceWorkOrder> parseWos(dynamic raw) {
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((e) => AssetMaintenanceWorkOrder.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }

    return AssetMaintenanceSummary(
      nextDueDate: parse(json['next_due_date']),
      lastDoneDate: parse(json['last_done_date']),
      scheduleTypeSummary: summary,
      openWorkOrders: parseWos(json['open_work_orders']),
      completedWorkOrders: parseWos(json['completed_work_orders']),
      pmCalendar: PmCalendarSummary.tryParse(json['pm_calendar']),
    );
  }

  @override
  List<Object?> get props => [
        nextDueDate,
        lastDoneDate,
        scheduleTypeSummary,
        openWorkOrders,
        completedWorkOrders,
        pmCalendar,
      ];
}
