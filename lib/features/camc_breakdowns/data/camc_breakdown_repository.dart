import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gssms_mobile/core/network/api_error.dart';
import 'package:gssms_mobile/core/network/dio_client.dart';
import 'package:gssms_mobile/features/camc_breakdowns/domain/models/camc_breakdown.dart';

final camcBreakdownRepositoryProvider =
    Provider<CamcBreakdownRepository>((ref) {
  return CamcBreakdownRepository(ref.watch(authenticatedDioProvider));
});

enum CamcFailure {
  offline,
  notFound,
  alreadyAcknowledged,
  other,
}

/// A CAMC call failed; [message] is safe to show to the user.
class CamcBreakdownException implements Exception {
  const CamcBreakdownException(
    this.message, {
    this.failure = CamcFailure.other,
    this.acknowledgedByName,
    this.acknowledgedAt,
  });

  final String message;
  final CamcFailure failure;
  final String? acknowledgedByName;
  final String? acknowledgedAt;

  @override
  String toString() => message;
}

const String kCamcOfflineMessage =
    "You're offline. Connect to the internet to view CAMC breakdowns.";
const String kCamcNotFoundMessage =
    'This CAMC breakdown is no longer available. It may have been restored or closed.';

/// Maps a failed call to a plain-English [CamcBreakdownException].
CamcBreakdownException mapCamcError(Object error) {
  if (error is CamcBreakdownException) return error;
  if (error is DioException) {
    if (classifyApiFailure(error) == ApiFailureKind.network) {
      return const CamcBreakdownException(kCamcOfflineMessage,
          failure: CamcFailure.offline);
    }
    final data = error.response?.data;
    final code = data is Map ? data['code']?.toString() : null;
    switch (code) {
      case 'CONTRACT_STAFF_ONLY':
        return const CamcBreakdownException(
            'CAMC breakdowns are only available to contract staff.');
      case 'CAMC_BREAKDOWN_NOT_FOUND':
        return const CamcBreakdownException(kCamcNotFoundMessage,
            failure: CamcFailure.notFound);
      case 'CAMC_CALL_ALREADY_ACKNOWLEDGED':
        final by =
            data is Map ? data['acknowledged_by_name']?.toString() : null;
        final at = data is Map ? data['acknowledged_at']?.toString() : null;
        return CamcBreakdownException(
          'Already acknowledged by ${by ?? 'a colleague'}'
          '${at == null ? '' : ' at ${_prettyIso(at)}'}.',
          failure: CamcFailure.alreadyAcknowledged,
          acknowledgedByName: by,
          acknowledgedAt: at,
        );
      case 'CAMC_CALL_RESTORED':
        return const CamcBreakdownException(
            'This breakdown has already been restored, so it no longer needs acknowledging.');
      case 'FIRM_INACTIVE':
        return const CamcBreakdownException(
            'Your firm is not active, so this breakdown cannot be acknowledged.');
      case 'CONCURRENT_UPDATE':
        return const CamcBreakdownException(
            'Someone else updated this breakdown at the same time. Please try again.');
    }
    if (error.response?.statusCode == 404) {
      return const CamcBreakdownException(kCamcNotFoundMessage,
          failure: CamcFailure.notFound);
    }
    return CamcBreakdownException(userFacingError(error));
  }
  return CamcBreakdownException(userFacingError(error));
}

String _prettyIso(String iso) {
  final d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return iso;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

/// Online-only access to the contract staff CAMC breakdown endpoints.
/// Nothing is cached or queued.
class CamcBreakdownRepository {
  CamcBreakdownRepository(this._dio);
  final Dio _dio;

  static const _base = '/api/v1/contracts/my-camc-breakdowns/';

  Future<List<CamcBreakdown>> list() async {
    try {
      final res = await _dio.get(_base);
      final data = res.data;
      final rows = data is List
          ? data
          : (data is Map && data['results'] is List
              ? data['results'] as List
              : const []);
      return [
        for (final r in rows)
          if (r is Map) CamcBreakdown.fromJson(Map<String, dynamic>.from(r)),
      ];
    } catch (e) {
      throw mapCamcError(e);
    }
  }

  Future<CamcBreakdown> get(int id) async {
    try {
      final res = await _dio.get('$_base$id/');
      return CamcBreakdown.fromJson(Map<String, dynamic>.from(res.data as Map));
    } catch (e) {
      throw mapCamcError(e);
    }
  }

  Future<CamcBreakdown> acknowledge(int id) async {
    try {
      final res = await _dio.post('$_base$id/acknowledge/');
      return CamcBreakdown.fromJson(Map<String, dynamic>.from(res.data as Map));
    } catch (e) {
      throw mapCamcError(e);
    }
  }
}
