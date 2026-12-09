import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gssms_mobile/core/config/app_config.dart';
import 'package:gssms_mobile/core/network/dio_client.dart';
import 'package:gssms_mobile/core/services/profile_photo_cache.dart';
import 'package:gssms_mobile/core/widgets/protected_network_image.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_controller.dart';

class _Recorder implements HttpClientAdapter {
  _Recorder({this.status = 200});
  final int status;
  final requests = <RequestOptions>[];
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    final headers = <String, List<String>>{
      Headers.contentTypeHeader: ['image/png'],
    };
    if (status == 302) headers['location'] = ['https://evil.example/x'];
    return ResponseBody.fromBytes(utf8.encode('PNGDATA'), status,
        headers: headers);
  }
}

const _config = AppConfig(
    baseUrl: 'https://backend.example', environment: AppEnvironment.prod);

Dio _authed(_Recorder adapter) {
  final dio = DioClient.create(
    config: _config,
    tokenProvider: () => 'tok',
    refreshTokenHandler: () async => null,
    onSessionExpired: () async {},
  );
  dio.httpClientAdapter = adapter;
  return dio;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('profile photo download goes through the authenticated Dio', () async {
    final adapter = _Recorder();
    final container = ProviderContainer(overrides: [
      appConfigProvider.overrideWithValue(_config),
      authenticatedDioProvider.overrideWithValue(_authed(adapter)),
    ]);
    addTearDown(container.dispose);
    final cache = container.read(profilePhotoCacheProvider);
    // Storage dir is not injectable via the provider; the request is made
    // before any disk write, so it is enough to observe the request.
    await cache.downloadAndCache(5, '/media/profile_pictures/a.png');
    expect(adapter.requests, hasLength(1));
    expect(adapter.requests.single.headers['Authorization'], 'Bearer tok');
    expect(adapter.requests.single.uri.host, 'backend.example');
  });

  test('profile photo never sends the token to a foreign origin', () async {
    final adapter = _Recorder();
    final cache = ProfilePhotoCache(
        baseUrl: _config.baseUrl, dio: _authed(adapter));
    await cache.downloadAndCache(5, 'https://evil.example/other/a.png');
    expect(adapter.requests, isEmpty);
    await cache.downloadAndCache(5, 'https://evil.example/media/a.png');
    expect(adapter.requests.single.uri.host, 'backend.example');
  });

  test('ProtectedMediaImage loads bytes via the supplied (pinned) Dio',
      () async {
    final adapter = _Recorder();
    final provider = ProtectedMediaImage(
        Uri.parse('https://backend.example/media/p.png'), 'tok',
        dio: _authed(adapter));
    final bytes = await provider.loadBytes();
    expect(utf8.decode(bytes), 'PNGDATA');
    expect(adapter.requests.single.headers['Authorization'], 'Bearer tok');
  });

  test('ProtectedMediaImage via Dio rejects redirects', () async {
    final adapter = _Recorder(status: 302);
    final provider = ProtectedMediaImage(
        Uri.parse('https://backend.example/media/p.png'), 'tok',
        dio: _authed(adapter));
    await expectLater(provider.loadBytes(), throwsA(anything));
    expect(adapter.requests, hasLength(1));
  });
}
