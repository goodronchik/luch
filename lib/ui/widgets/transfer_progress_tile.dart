import 'package:material_ui/material_ui.dart';

import '../../core/platform/platform_info.dart';
import '../../core/protocol/transfer_models.dart';
import '../theme/app_theme.dart';
import 'file_visuals.dart';

class TransferProgressTile extends StatelessWidget {
  const TransferProgressTile({
    super.key,
    required this.progress,
    this.onTapOpen,
    this.onTapOpenFolder,
    this.onTapShare,
  });

  final TransferProgress progress;
  final VoidCallback? onTapOpen;
  final VoidCallback? onTapOpenFolder;
  final VoidCallback? onTapShare;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final isSend = progress.direction == TransferDirection.sent;
    final canOpen = !isSend &&
        progress.status == TransferStatus.completed &&
        progress.savedPath != null &&
        onTapOpen != null;
    final preview = (canOpen && progress.savedPath != null)
        ? PlatformInfo.buildImagePreview(progress.savedPath!, size: 40)
        : null;
    final statusColor = switch (progress.status) {
      TransferStatus.completed => AppTheme.success,
      TransferStatus.failed => AppTheme.danger,
      TransferStatus.transferring => cs.primary,
      TransferStatus.pending => Theme.of(context).hintColor,
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.surfaceAlt : AppTheme.lightSurfaceAlt,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? AppTheme.border : AppTheme.lightBorder,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: canOpen ? onTapOpen : null,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (preview != null)
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => showImagePreviewDialog(
                        context,
                        title: progress.fileName,
                        path: progress.savedPath!,
                        onOpenFile: onTapOpen,
                        onOpenFolder: onTapOpenFolder,
                        onShare: onTapShare,
                      ),
                      child: Tooltip(
                        message: 'Просмотр фото',
                        child: preview,
                      ),
                    )
                  else
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        fileIconForName(progress.fileName),
                        size: 18,
                        color: statusColor,
                      ),
                    ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      progress.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        decoration:
                            canOpen ? TextDecoration.underline : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (canOpen) ...[
                    if (PlatformInfo.supportsNativeShareFile &&
                        onTapShare != null) ...[
                      Material(
                        color: cs.primary.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: onTapShare,
                          child: Tooltip(
                            message: 'Поделиться',
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Icon(
                                Icons.share_rounded,
                                size: 16,
                                color: cs.primary,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Material(
                      color: cs.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: onTapOpenFolder ?? onTapOpen,
                        child: Tooltip(
                          message: 'Открыть папку с файлом',
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.folder_open_rounded,
                                    size: 16, color: cs.primary),
                                const SizedBox(width: 5),
                                Text(
                                  'Открыть',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: cs.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ] else
                    Text(
                      _statusText(),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: statusColor,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: progress.status == TransferStatus.completed
                      ? 1.0
                      : progress.fraction,
                  minHeight: 6,
                  backgroundColor: isDark ? AppTheme.bg : AppTheme.lightBg,
                  valueColor: AlwaysStoppedAnimation<Color>(statusColor),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${formatBytes(progress.bytesTransferred)} / ${formatBytes(progress.totalBytes)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (progress.peerLabel != null)
                    Flexible(
                      child: Text(
                        progress.peerLabel!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                ],
              ),
              if (progress.errorMessage != null) ...[
                const SizedBox(height: 4),
                Text(
                  progress.errorMessage!,
                  style: const TextStyle(fontSize: 11, color: AppTheme.danger),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _statusText() {
    switch (progress.status) {
      case TransferStatus.pending:
        return 'Ожидание';
      case TransferStatus.transferring:
        if (progress.speedBytesPerSec <= 0) {
          return '${(progress.fraction * 100).round()}%';
        }
        final eta = formatEta(
          progress.totalBytes - progress.bytesTransferred,
          progress.speedBytesPerSec,
        );
        final speed = formatSpeed(progress.speedBytesPerSec);
        return eta != null ? '$speed • $eta' : speed;
      case TransferStatus.completed:
        return 'Готово';
      case TransferStatus.failed:
        return 'Ошибка';
    }
  }
}
