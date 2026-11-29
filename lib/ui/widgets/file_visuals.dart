import 'package:material_ui/material_ui.dart';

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
