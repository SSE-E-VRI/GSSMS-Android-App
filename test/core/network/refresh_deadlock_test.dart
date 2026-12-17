import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/core/config/app_config.dart';
import 'package:gssms_mobile/core/network/dio_client.dart';
import 'package:gssms_mobile/features/auth/data/auth_api_service.dart';

/// Answers every request with 401 so a failing refresh is exercised.
class _Always401 implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    return ResponseBody.fromString(jsonEncode({'detail': 'nope'}), 401,
        headers: {
          Headers.contentTypeHeader: ['application/json']
        });
  }
}

void main() {
  const config = AppConfig(
      baseUrl: 'http://127.0.0.1:8765', environment: AppEnvironment.dev);

  test('failing token refresh does not deadlock the original request',
      () async {
    final refreshClient = DioClient.createRefreshClient(config: config)
      ..httpClientAdapter = _Always401();
    late final AuthApiService api;
    final client = DioClient.create(
      config: config,
      tokenProvider: () => 'old',
      refreshTokenHandler: () async {
        final tokens = await api.refreshToken('r');
        return tokens.accessToken;
      },
      onSessionExpired: () async {},
    );
    client.httpClientAdapter = _Always401();
    api = AuthApiService(client, refreshDio: refreshClient);

    await expectLater(
      client
          .get<dynamic>('/api/v1/users/1/')
          .timeout(const Duration(seconds: 5)),
      throwsA(isA<DioException>()),
    );
  });

  test('refresh client has no interceptors and a bounded timeout', () {
    final c = DioClient.createRefreshClient(config: config);
    expect(c.interceptors.whereType<QueuedInterceptor>(), isEmpty);
    expect(c.options.receiveTimeout, const Duration(seconds: 20));
  });
}
