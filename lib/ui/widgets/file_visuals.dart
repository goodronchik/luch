import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_version.dart';
import '../../core/platform/platform_info.dart';

/// Opens a dialog highlighting the auto-detected OS installer and listing all platforms.
void showDownloadsDialog(
  BuildContext context, {
  required String serverOrigin,
}) {
  final osKey = PlatformInfo.hostOsKey;
  final recommended = luchDownloadForOsKey(osKey);
  final cs = Theme.of(context).colorScheme;

  showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset(
                'assets/images/luch_icon.png',
                width: 34,
                height: 34,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Скачать «Луч»',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    'Установщики для всех устройств',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w400),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (recommended != null) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: cs.primary.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Определена ваша система: ${recommended.title}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          recommended.installTip,
                          style: Theme.of(dialogContext).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton.icon(
                          onPressed: () {
                            launchUrl(
                              Uri.parse(recommended.urlForOrigin(serverOrigin)),
                              mode: LaunchMode.externalApplication,
                            );
                          },
                          icon: const Icon(Icons.download_rounded),
                          label: Text('Скачать ${recommended.title}'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                Text(
                  'Все платформы',
                  style: Theme.of(dialogContext)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                for (final item in luchPlatformDownloads)
                  ListTile(
                    dense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    leading: Icon(
                      deviceIconForName(item.osKey),
                      color: item.osKey == osKey ? cs.primary : null,
                    ),
                    title: Text(
                      item.title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(item.subtitle),
                    trailing: const Icon(Icons.download_rounded, size: 20),
                    onTap: () {
                      launchUrl(
                        Uri.parse(item.urlForOrigin(serverOrigin)),
                        mode: LaunchMode.externalApplication,
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Закрыть'),
          ),
        ],
      );
    },
  );
}

/// Opens a fullscreen zoomable photo preview modal when [path] is an image.
void showImagePreviewDialog(
  BuildContext context, {
  required String title,
  required String path,
  VoidCallback? onOpenFile,
  VoidCallback? onOpenFolder,
  VoidCallback? onShare,
}) {
  final imageWidget = PlatformInfo.buildFullscreenImage(path);
  if (imageWidget == null) {
    onOpenFile?.call();
    return;
  }
  showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760, maxHeight: 680),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    if (PlatformInfo.supportsNativeShareFile &&
                        onShare != null)
                      IconButton(
                        tooltip: 'Поделиться',
                        icon: const Icon(Icons.share_rounded),
                        onPressed: () {
                          Navigator.of(dialogContext).pop();
                          onShare();
                        },
                      ),
                    if (onOpenFolder != null)
                      IconButton(
                        tooltip: 'Открыть папку',
                        icon: const Icon(Icons.folder_open_rounded),
                        onPressed: () {
                          Navigator.of(dialogContext).pop();
                          onOpenFolder();
                        },
                      ),
                    IconButton(
                      tooltip: 'Закрыть',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(dialogContext).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: Container(
                  width: double.infinity,
                  color: Colors.black.withValues(alpha: 0.28),
                  child: InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 4.5,
                    child: Center(child: imageWidget),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Chooses an appropriate icon for a paired device name (`Android`, `MacBook`, `Web`, etc.).
IconData deviceIconForName(String name) {
  final lower = name.toLowerCase();
  if (lower.contains('браузер') || lower.contains('web')) {
    return Icons.language_rounded;
  }
  if (lower.contains('android') ||
      lower.contains('iphone') ||
      lower.contains('ios') ||
      lower.contains('телефон') ||
      lower.contains('phone') ||
      lower.contains('pixel') ||
      lower.contains('samsung') ||
      lower.contains('xiaomi')) {
    return Icons.smartphone_rounded;
  }
  if (lower.contains('ipad') || lower.contains('tablet')) {
    return Icons.tablet_mac_rounded;
  }
  if (lower.contains('mac') || lower.contains('windows') || lower.contains('linux')) {
    return Icons.laptop_mac_rounded;
  }
  return Icons.devices_rounded;
}

/// Chooses an appropriate file icon based on filename extension.
IconData fileIconForName(String fileName) {
  final dot = fileName.lastIndexOf('.');
  final ext = dot >= 0 ? fileName.substring(dot + 1).toLowerCase() : '';
  switch (ext) {
    case 'jpg':
    case 'jpeg':
    case 'png':
    case 'webp':
    case 'gif':
    case 'heic':
    case 'svg':
      return Icons.image_outlined;
    case 'mp4':
    case 'mov':
    case 'mkv':
    case 'avi':
    case 'webm':
      return Icons.videocam_outlined;
    case 'mp3':
    case 'wav':
    case 'ogg':
    case 'flac':
    case 'm4a':
      return Icons.audiotrack_outlined;
    case 'zip':
    case 'tar':
    case 'gz':
    case 'rar':
    case '7z':
      return Icons.folder_zip_outlined;
    case 'apk':
    case 'ipa':
    case 'dmg':
    case 'exe':
    case 'deb':
    case 'msi':
      return Icons.apps_rounded;
    case 'pdf':
    case 'doc':
    case 'docx':
    case 'txt':
    case 'md':
      return Icons.description_outlined;
    default:
      return Icons.insert_drive_file_outlined;
  }
}

/// Formats estimated remaining transfer time when speed is positive.
String? formatEta(int remainingBytes, double bytesPerSec) {
  if (remainingBytes <= 0 || bytesPerSec <= 1024) return null;
  final seconds = (remainingBytes / bytesPerSec).ceil();
  if (seconds <= 1) return '<1 сек';
  if (seconds < 60) return '~$seconds сек';
  final minutes = seconds ~/ 60;
  final remSec = seconds % 60;
  if (minutes < 60) {
    return remSec > 0 ? '~$minutes мин $remSec с' : '~$minutes мин';
  }
  final hours = minutes ~/ 60;
  return '~$hours ч ${minutes % 60} м';
}
