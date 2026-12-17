/// A CAMC breakdown call the signed-in contract staff member's firm was
/// called for (`GET contracts/my-camc-breakdowns/`).
class CamcBreakdown {
  const CamcBreakdown({
    required this.id,
    required this.breakdownRef,
    this.title,
    this.description,
    this.stationName,
    this.depotName,
    this.divisionName,
    this.assetUniqueId,
    this.assetTypeName,
    this.assetCategoryName,
    this.assetMicroLocation,
    this.failureDate,
    this.failureTime,
    this.intimatedAt,
    this.intimationMode,
    this.contractorComplaintNumber,
    this.arrivedAt,
    this.loaNumber,
    this.acknowledged = false,
    this.acknowledgedAt,
    this.acknowledgedByName,
    this.acknowledgedByMe = false,
  });

  final int id;
  final String breakdownRef;
  final String? title;
  final String? description;
  final String? stationName;
  final String? depotName;
  final String? divisionName;
  final String? assetUniqueId;
  final String? assetTypeName;
  final String? assetCategoryName;
  final String? assetMicroLocation;
  final String? failureDate;
  final String? failureTime;
  final DateTime? intimatedAt;
  final String? intimationMode;
  final String? contractorComplaintNumber;
  final DateTime? arrivedAt;
  final String? loaNumber;
  final bool acknowledged;
  final DateTime? acknowledgedAt;
  final String? acknowledgedByName;
  final bool acknowledgedByMe;

  factory CamcBreakdown.fromJson(Map<String, dynamic> json) {
    String? str(String key) {
      final v = json[key];
      if (v == null) return null;
      final s = v.toString();
      return s.isEmpty ? null : s;
    }

    DateTime? dt(String key) {
      final s = str(key);
      return s == null ? null : DateTime.tryParse(s);
    }

    final rawId = json['id'];
    return CamcBreakdown(
      id: rawId is int ? rawId : int.parse(rawId.toString()),
      breakdownRef: str('breakdown_ref') ?? '',
      title: str('title'),
      description: str('description'),
      stationName: str('station_name'),
      depotName: str('depot_name'),
      divisionName: str('division_name'),
      assetUniqueId: str('asset_unique_id'),
      assetTypeName: str('asset_type_name'),
      assetCategoryName: str('asset_category_name'),
      assetMicroLocation: str('asset_micro_location'),
      failureDate: str('failure_date'),
      failureTime: str('failure_time'),
      intimatedAt: dt('intimated_at'),
      intimationMode: str('intimation_mode'),
      contractorComplaintNumber: str('contractor_complaint_number'),
      arrivedAt: dt('arrived_at'),
      loaNumber: str('loa_number'),
      acknowledged: json['acknowledged'] == true,
      acknowledgedAt: dt('acknowledged_at'),
      acknowledgedByName: str('acknowledged_by_name'),
      acknowledgedByMe: json['acknowledged_by_me'] == true,
    );
  }
}
