import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gssms_mobile/core/config/app_config.dart';
import 'package:gssms_mobile/core/network/dio_client.dart';
import 'package:gssms_mobile/features/auth/domain/rbac.dart';
import 'package:gssms_mobile/features/auth/presentation/controllers/auth_controller.dart';

/// Only the configured backend origin may receive session credentials.
///
/// A backend media URL (`/media/...`) is fetched from the configured origin
/// whatever origin the server wrote into it — the web client and the report
/// do the same. Behind the public tunnel the server builds absolute URLs from
/// forwarded headers, so a proxy that drops `X-Forwarded-Proto` or rewrites
/// the host would otherwise leave every evidence photo blank. The request
/// still only ever goes to [AppConfig.baseUrl].
Uri? trustedMediaUri(String value, AppConfig config) {
  try {
    final base = Uri.parse(config.baseUrl);
    var uri = base.resolve(value.trim());
    if (value.trim().isNotEmpty &&
        uri.hasScheme &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.userInfo.isEmpty &&
        !uri.hasFragment &&
        (uri.path.startsWith('/media/') || uri.path.startsWith('/api/v1/media/'))) {
      uri = base.replace(
        path: uri.path,
        query: uri.hasQuery ? uri.query : null,
      );
    }
    if (value.trim().isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        uri.scheme != base.scheme ||
        uri.host != base.host ||
        uri.port != base.port ||
        (uri.scheme != 'https' && !(config.isDev && uri.scheme == 'http'))) {
      return null;
    }
    return uri;
  } catch (_) {
    return null;
  }
}

/// Authenticated native image loader. Redirects are rejected, including redirects
/// to subdomains. Cache identity includes the session token to isolate users.
@immutable
class ProtectedMediaImage extends ImageProvider<ProtectedMediaImage> {
  const ProtectedMediaImage(this.uri, this.token, {this.dio});
  final Uri uri;
  final String? token;

  /// When supplied (the app's authenticated, SPKI-pinned client), bytes are
  /// fetched through it instead of a raw [HttpClient], so certificate pinning
  /// applies to requests that carry the bearer token. Not part of identity.
  final Dio? dio;
  @override
  Future<ProtectedMediaImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(
          ProtectedMediaImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async =>
      decode(await ui.ImmutableBuffer.fromUint8List(await loadBytes()));

  @visibleForTesting
  Future<Uint8List> loadBytes() async {
    final viaDio = dio;
    if (viaDio != null) return _loadViaDio(viaDio);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request =
          await client.getUrl(uri).timeout(const Duration(seconds: 15));
      request.followRedirects = false;
      if (token != null && token!.isNotEmpty) {
        request.headers.set('Authorization', 'Bearer $token');
      }
      final response =
          await request.close().timeout(const Duration(seconds: 15));
      if (response.statusCode != HttpStatus.ok) {
        throw const HttpException('Photo unavailable');
      }
      const limit = 30 * 1024 * 1024;
      if (response.contentLength > limit) {
        throw const HttpException('Photo too large');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 15))) {
        if (bytes.length + chunk.length > limit) {
          throw const HttpException('Photo too large');
        }
        bytes.add(chunk);
      }
      return bytes.takeBytes();
    } catch (_) {
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<Uint8List> _loadViaDio(Dio client) async {
    const limit = 30 * 1024 * 1024;
    try {
      final response = await client.getUri<List<int>>(
        uri,
        options: Options(
          responseType: ResponseType.bytes,
          followRedirects: false,
          validateStatus: (code) => code == HttpStatus.ok,
          receiveTimeout: const Duration(seconds: 15),
        ),
      );
      final data = response.data;
      if (data == null || data.length > limit) {
        throw const HttpException('Photo unavailable');
      }
      return data is Uint8List ? data : Uint8List.fromList(data);
    } catch (_) {
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is ProtectedMediaImage && other.uri == uri && other.token == token;
  @override
  int get hashCode => Object.hash(uri, token);
}

class ProtectedNetworkImage extends ConsumerWidget {
  const ProtectedNetworkImage(this.url,
      {super.key,
      this.headers,
      this.fit,
      this.cacheWidth,
      this.errorBuilder,
      this.loadingBuilder});
  final String url;
  // Kept for existing attachment APIs. Credentials are always read from the
  // current session instead of trusting captured headers from an old screen.
  final Map<String, String>? headers;
  final BoxFit? fit;
  final int? cacheWidth;
  final ImageErrorWidgetBuilder? errorBuilder;
  final ImageLoadingBuilder? loadingBuilder;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final uri = trustedMediaUri(url, config);
    if (uri == null) {
      return errorBuilder?.call(
              context, const FormatException('Untrusted photo origin'), null) ??
          const Icon(Icons.broken_image_outlined);
    }
    final token =
        sessionFromAuth(ref.watch(authControllerProvider))?.accessToken;
    return Image(
        image: ResizeImage.resizeIfNeeded(
            cacheWidth,
            null,
            ProtectedMediaImage(uri, token,
                dio: ref.watch(authenticatedDioProvider))),
        fit: fit,
        errorBuilder: errorBuilder,
        loadingBuilder: loadingBuilder);
  }
}
