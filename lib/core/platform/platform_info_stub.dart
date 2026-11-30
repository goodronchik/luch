import 'package:flutter/widgets.dart';

import '../protocol/transfer_models.dart';

abstract final class PlatformInfo {
  static String get hostOsKey => 'unknown';
  static String platformLabel() => 'Unknown';
  static String defaultDeviceName() => 'Луч';
  static bool get isWeb => false;
  static bool get isDesktopNative => false;
  static bool get supportsLiveCamera => false;
  static bool get supportsLocalLanServer => false;
  static bool get supportsNativeShareFile => false;
  static String? consumeInitialPairSecret() => null;
  static Future<String?> consumeInitialDeepLink() async => null;
  static Future<IncomingSharePayload?> consumeInitialIncomingShare() async =>
      null;
  static void listenIncomingDeepLinks(
    void Function(String link) onLink, {
    void Function(IncomingSharePayload share)? onShare,
  }) {}
  static Future<bool> shareFile(String path) async => false;
  static Future<void> showNotification({
    required String title,
    required String body,
  }) async {}
  static Future<void> updateTrayPresence({
    required bool online,
    required int onlineCount,
  }) async {}
  static Future<void> setForegroundTransferActive({
    required bool active,
    String title = '',
    String body = '',
  }) async {}
  static Future<IncomingSharePayload?> readClipboardPayload() async => null;
  static Future<void> hapticLight() async {}
  static Future<void> hapticMedium() async {}
  static Widget? buildFullscreenImage(String path) => null;
  static Widget? buildImagePreview(String path, {double size = 44}) => null;
  static Future<bool> openFolder(String path) async => false;
  static Future<String?> openFile(String path) async => 'Не поддерживается';
  static Future<String?> downloadAndInstallAndroidApk(
    String url, {
    void Function(double? progress, String statusText)? onProgress,
  }) async =>
      'Не поддерживается';
  static Future<String?> openFileFolder(String path) async =>
      'Не поддерживается';
}
