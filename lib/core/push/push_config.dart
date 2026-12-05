import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

/// Firebase settings supplied at build time through `--dart-define`.
///
/// No `google-services.json` is used; when any value is missing push is simply
/// off and the app behaves exactly as before.
class PushConfig {
  const PushConfig({
    this.apiKey = const String.fromEnvironment('FCM_API_KEY'),
    this.appId = const String.fromEnvironment('FCM_APP_ID'),
    this.senderId = const String.fromEnvironment('FCM_SENDER_ID'),
    this.projectId = const String.fromEnvironment('FCM_PROJECT_ID'),
    bool? isAndroid,
  }) : _isAndroid = isAndroid;

  final String apiKey;
  final String appId;
  final String senderId;
  final String projectId;
  final bool? _isAndroid;

  bool get _android => _isAndroid ?? (!kIsWeb && Platform.isAndroid);

  bool get isConfigured =>
      _android &&
      apiKey.isNotEmpty &&
      appId.isNotEmpty &&
      senderId.isNotEmpty &&
      projectId.isNotEmpty;

  FirebaseOptions toFirebaseOptions() => FirebaseOptions(
        apiKey: apiKey,
        appId: appId,
        messagingSenderId: senderId,
        projectId: projectId,
      );
}
