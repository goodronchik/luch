import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import '../protocol/transfer_models.dart';
import '../webrtc/pairing.dart';
import 'file_io_adapter_web.dart' as web_io;

abstract final class PlatformInfo {
  static String platformLabel() => 'Web';

  static String get hostOsKey {
    final ua = web.window.navigator.userAgent;
    final maxTouch = web.window.navigator.maxTouchPoints;
    if (ua.contains('Android')) return 'android';
    if (ua.contains('iPhone') ||
        ua.contains('iPad') ||
        ua.contains('iPod') ||
        (ua.contains('Macintosh') && maxTouch > 1)) {
      return 'ios';
    }
    if (ua.contains('Mac')) return 'macos';
    if (ua.contains('Windows')) return 'windows';
    if (ua.contains('Linux') || ua.contains('X11')) return 'linux';
    return 'unknown';
  }

  static String defaultDeviceName() {
    final ua = web.window.navigator.userAgent;
    if (ua.contains('Android')) return 'Браузер (Android)';
    if (ua.contains('iPhone') || ua.contains('iPad')) return 'Браузер (iOS)';
    if (ua.contains('Mac')) return 'Браузер (macOS)';
    if (ua.contains('Windows')) return 'Браузер (Windows)';
    if (ua.contains('Linux')) return 'Браузер (Linux)';
    return 'Браузер';
  }

  static bool get isWeb => true;
  static bool get isDesktopNative => false;
  static bool get supportsLiveCamera => true;
  static bool get supportsLocalLanServer => false;
  static bool get supportsNativeShareFile => false;

  static String? consumeInitialPairSecret() {
    final href = web.window.location.href;
    final secret = LuchPairing.parsePairInput(href);
    if (secret != null) {
      final uri = Uri.tryParse(href);
      if (uri != null) {
        final clean = uri.replace(fragment: '').toString();
        web.window.history.replaceState(null, '', clean);
      }
    }
    return secret;
  }

  static Future<String?> consumeInitialDeepLink() async {
    return consumeInitialPairSecret();
  }

  static Future<IncomingSharePayload?> consumeInitialIncomingShare() async {
    final uri = Uri.tryParse(web.window.location.href);
    if (uri == null) return null;
    final qp = uri.queryParameters;
    final parts = <String>[
      if ((qp['share_title'] ?? '').trim().isNotEmpty) qp['share_title']!.trim(),
      if ((qp['share_text'] ?? '').trim().isNotEmpty) qp['share_text']!.trim(),
      if ((qp['share_url'] ?? '').trim().isNotEmpty) qp['share_url']!.trim(),
    ];
    if (parts.isEmpty) return null;
    final cleanParams = Map<String, String>.from(qp)
      ..remove('share_title')
      ..remove('share_text')
      ..remove('share_url');
    final clean = uri
        .replace(queryParameters: cleanParams.isEmpty ? null : cleanParams)
        .toString();
    web.window.history.replaceState(null, '', clean);
    return IncomingSharePayload(text: parts.join('\n'));
  }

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

  static Future<IncomingSharePayload?> readClipboardPayload() async {
    try {
      final clip = await Clipboard.getData(Clipboard.kTextPlain);
      final text = clip?.text?.trim() ?? '';
      if (text.isNotEmpty) return IncomingSharePayload(text: text);
    } catch (_) {}
    return null;
  }

  static Future<void> hapticLight() async {}
  static Future<void> hapticMedium() async {}

  static Widget? buildFullscreenImage(String path) {
    final bytes = web_io.getCachedWebFileBytes(path);
    if (bytes == null) return null;
    return Image.memory(
      bytes,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
  }

  static Widget? buildImagePreview(String path, {double size = 44}) {
    final bytes = web_io.getCachedWebFileBytes(path);
    if (bytes == null) return null;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.memory(
        bytes,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: (size * 3).round(),
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
  }

  static Future<bool> openFolder(String path) async => false;

  static Future<String?> openFile(String path) async {
    final ok = web_io.reopenCachedWebFile(path);
    if (ok) return null;
    return 'Файл уже сохранён в загрузки браузера';
  }

  static Future<String?> downloadAndInstallAndroidApk(
    String url, {
    void Function(double? progress, String statusText)? onProgress,
  }) async =>
      null;

  static Future<String?> openFileFolder(String path) async {
    return 'Откройте папку «Загрузки» вашего браузера';
  }
}
