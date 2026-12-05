import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gssms_mobile/core/network/dio_client.dart';

/// Registers/unregisters this device's FCM token with the backend.
class PushDeviceApi {
  PushDeviceApi(this._dio);

  final Dio _dio;

  /// Expects 204.
  Future<void> register(String token) async {
    await _dio.post<void>(
      '/api/v1/notifications/devices/register/',
      data: {'token': token, 'platform': 'ANDROID'},
    );
  }

  /// Expects 204.
  Future<void> unregister(String token) async {
    await _dio.post<void>(
      '/api/v1/notifications/devices/unregister/',
      data: {'token': token},
    );
  }
}

final pushDeviceApiProvider = Provider<PushDeviceApi>(
    (ref) => PushDeviceApi(ref.watch(authenticatedDioProvider)));
