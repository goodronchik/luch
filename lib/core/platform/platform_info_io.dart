import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../protocol/transfer_models.dart';

abstract final class PlatformInfo {
  static const MethodChannel _deepLinkChannel =
      MethodChannel('app.luch.luch/deep_link');

  static String get hostOsKey {
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isWindows) return 'windows';
    if (Platform.isLinux) return 'linux';
    return 'unknown';
  }

  static String platformLabel() {
    if (Platform.isAndroid) return 'Android';
    if (Platform.isIOS) return 'iOS';
    if (Platform.isWindows) return 'Windows';
    if (Platform.isLinux) return 'Linux';
    if (Platform.isMacOS) return 'macOS';
    return Platform.operatingSystem;
  }

  static String defaultDeviceName() {
    final host = Platform.localHostname.trim();
    final os = platformLabel();
    if (host.isEmpty || host.toLowerCase() == 'localhost') {
      return 'Луч ($os)';
    }
    return '$host ($os)';
  }

  static bool get isWeb => false;

  static bool get isDesktopNative =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  static bool get supportsLiveCamera =>
      Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

  static bool get supportsLocalLanServer => true;

  static bool get supportsNativeShareFile =>
      Platform.isAndroid || Platform.isMacOS;

  static String? consumeInitialPairSecret() => null;

  static Future<String?> consumeInitialDeepLink() async {
    if (!Platform.isAndroid && !Platform.isIOS) return null;
    try {
      final link = await _deepLinkChannel.invokeMethod<String>('getInitialLink');
      return (link != null && link.trim().isNotEmpty) ? link.trim() : null;
    } catch (_) {
      return null;
    }
  }

  static Future<IncomingSharePayload?> consumeInitialIncomingShare() async {
    if (!Platform.isAndroid) return null;
    try {
      final raw = await _deepLinkChannel
          .invokeMapMethod<String, dynamic>('getInitialShare');
      return _parseShareMap(raw);
    } catch (_) {
      return null;
    }
  }

  static void listenIncomingDeepLinks(
    void Function(String link) onLink, {
    void Function(IncomingSharePayload share)? onShare,
  }) {
    if (!Platform.isAndroid && !Platform.isIOS && !Platform.isMacOS) return;
    _deepLinkChannel.setMethodCallHandler((call) async {
      if (call.method == 'onLink') {
        final raw = call.arguments;
        if (raw is String && raw.trim().isNotEmpty) {
          onLink(raw.trim());
        }
      } else if (call.method == 'onShare' && onShare != null) {
        final args = call.arguments;
        if (args is Map) {
          final parsed = _parseShareMap(Map<String, dynamic>.from(args));
          if (parsed != null && !parsed.isEmpty) {
            onShare(parsed);
          }
        }
      }
    });
  }

  static IncomingSharePayload? _parseShareMap(Map<String, dynamic>? raw) {
    if (raw == null) return null;
    final text = raw['text'] as String?;
    final rawPaths = raw['paths'];
    final paths = <String>[];
    if (rawPaths is List) {
      for (final item in rawPaths) {
        if (item is String && item.isNotEmpty) paths.add(item);
      }
    }
    final payload = IncomingSharePayload(text: text, paths: paths);
    return payload.isEmpty ? null : payload;
  }

  static Future<bool> shareFile(String path) async {
    if (!supportsNativeShareFile || path.isEmpty) return false;
    try {
      final ok = await _deepLinkChannel
          .invokeMethod<bool>('shareFile', {'path': path});
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> showNotification({
    required String title,
    required String body,
  }) async {
    if (!Platform.isAndroid && !Platform.isMacOS) return;
    try {
      await _deepLinkChannel.invokeMethod<bool>('notify', {
        'title': title,
        'body': body,
      });
    } catch (_) {}
  }

  static Future<void> updateTrayPresence({
    required bool online,
    required int onlineCount,
  }) async {
    if (!Platform.isMacOS) return;
    try {
      await _deepLinkChannel.invokeMethod<bool>('updatePresence', {
        'online': online,
        'onlineCount': onlineCount,
      });
    } catch (_) {}
  }

  static Future<void> setForegroundTransferActive({
    required bool active,
    String title = 'Передача «Луч»',
    String body = 'Выполняется передача данных...',
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _deepLinkChannel.invokeMethod<bool>('setForegroundTransfer', {
        'active': active,
        'title': title,
        'body': body,
      });
    } catch (_) {}
  }

  static Future<IncomingSharePayload?> readClipboardPayload() async {
    if (Platform.isMacOS) {
      try {
        final raw = await _deepLinkChannel
            .invokeMapMethod<String, dynamic>('readClipboard');
        final parsed = _parseShareMap(raw);
        if (parsed != null && !parsed.isEmpty) return parsed;
      } catch (_) {}
    }
    try {
      final clip = await Clipboard.getData(Clipboard.kTextPlain);
      final text = clip?.text?.trim() ?? '';
      if (text.isNotEmpty) return IncomingSharePayload(text: text);
    } catch (_) {}
    return null;
  }

  static Future<void> hapticLight() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      await HapticFeedback.lightImpact();
    } catch (_) {}
  }

  static Future<void> hapticMedium() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      await HapticFeedback.mediumImpact();
    } catch (_) {}
  }

  static Widget? buildFullscreenImage(String path) {
    if (path.isEmpty) return null;
    final file = File(path);
    if (!file.existsSync()) return null;
    return Image.file(
      file,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
  }

  static Widget? buildImagePreview(String path, {double size = 44}) {
    if (path.isEmpty) return null;
    final lower = path.toLowerCase();
    final isImg = lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif');
    if (!isImg) return null;
    final file = File(path);
    if (!file.existsSync()) return null;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.file(
        file,
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: (size * 3).round(),
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
  }

  static Future<bool> openFolder(String path) async {
    if (!isDesktopNative) return false;
    return launchUrl(Uri.directory(path));
  }

  static Future<String?> openFile(String path) async {
    if (path.isEmpty) return 'Путь к файлу не найден';
    final file = File(path);
    if (!await file.exists()) {
      return 'Файл не найден на устройстве';
    }
    final result = await OpenFilex.open(path);
    if (result.type == ResultType.done) return null;
    return result.message.isNotEmpty
        ? result.message
        : 'Не удалось открыть файл';
  }

  /// Downloads APK into cache/updates/ and opens the Android package installer.
  static Future<String?> downloadAndInstallAndroidApk(
    String url, {
    void Function(double? progress, String statusText)? onProgress,
  }) async {
    if (!Platform.isAndroid) return null;
    final client = http.Client();
    IOSink? sink;
    try {
      final req = http.Request('GET', Uri.parse(url));
      final resp = await client.send(req).timeout(const Duration(seconds: 25));
      if (resp.statusCode != 200) {
        return 'Сервер вернул ошибку HTTP ${resp.statusCode}';
      }
      final tmp = await getTemporaryDirectory();
      final updatesDir = Directory('${tmp.path}/updates');
      await updatesDir.create(recursive: true);
      final outFile = File('${updatesDir.path}/Luch-Android.apk');
      sink = outFile.openWrite();

      final total = resp.contentLength ?? 0;
      var received = 0;
      await for (final chunk in resp.stream) {
        sink.add(chunk);
        received += chunk.length;
        final frac = total > 0 ? (received / total).clamp(0.0, 1.0) : null;
        final mb = (received / (1024 * 1024)).toStringAsFixed(1);
        final totalMb =
            total > 0 ? '/ ${(total / (1024 * 1024)).toStringAsFixed(1)} МБ' : 'МБ';
        onProgress?.call(frac, 'Загрузка: $mb $totalMb');
      }
      await sink.flush();
      await sink.close();
      sink = null;

      onProgress?.call(1.0, 'Запускаем установщик...');
      final res = await OpenFilex.open(outFile.path);
      if (res.type == ResultType.done) return null;
      return res.message.isNotEmpty
          ? res.message
          : 'Откройте файл ${outFile.path}';
    } catch (e) {
      return 'Ошибка загрузки APK: $e';
    } finally {
      await sink?.close();
      client.close();
    }
  }

  /// Opens the directory containing [path] (a downloaded file path or directory path).
  static Future<String?> openFileFolder(String path) async {
    if (path.isEmpty) return 'Папка не указана';
    final entityType = await FileSystemEntity.type(path);
    final dirPath = entityType == FileSystemEntityType.directory
        ? path
        : File(path).parent.path;

    if (Platform.isMacOS) {
      final args = entityType == FileSystemEntityType.file
          ? ['-R', path]
          : [dirPath];
      final res = await Process.run('open', args);
      if (res.exitCode == 0) return null;
      return 'Не удалось открыть Finder: $dirPath';
    }

    if (Platform.isWindows) {
      if (entityType == FileSystemEntityType.file) {
        await Process.run('explorer', ['/select,', path]);
        return null;
      }
      final ok = await launchUrl(Uri.directory(dirPath));
      return ok ? null : 'Папка: $dirPath';
    }

    if (Platform.isLinux) {
      final ok = await launchUrl(Uri.directory(dirPath));
      return ok ? null : 'Папка: $dirPath';
    }

    if (Platform.isAndroid) {
      try {
        final opened =
            await _deepLinkChannel.invokeMethod<bool>('openFolder') ?? false;
        if (opened) return null;
      } catch (_) {}
      return 'Папка сохранения: $dirPath';
    }

    if (Platform.isIOS) {
      return 'Файлы сохраняются в «Файлы» → «Луч» ($dirPath)';
    }

    return 'Папка: $dirPath';
  }
}
