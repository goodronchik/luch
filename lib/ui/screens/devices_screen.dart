import 'package:material_ui/material_ui.dart';

import '../../core/platform/platform_info.dart';
import '../../core/protocol/transfer_models.dart';
import '../../core/storage/paired_devices_store.dart';
import '../../state/luch_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/file_visuals.dart';

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({
    super.key,
    required this.controller,
    required this.onJumpToSend,
  });

  final LuchController controller;
  final VoidCallback onJumpToSend;

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _historyQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openHistoryEntry(
    BuildContext context,
    TransferHistoryEntry entry,
  ) async {
    final err = await widget.controller.openReceivedFile(entry.localPath);
    if (err != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err)),
      );
    }
  }

  Future<void> _openHistoryFolder(
    BuildContext context,
    TransferHistoryEntry entry,
  ) async {
    final err = await widget.controller.openReceivedFolder(entry.localPath);
    if (err != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err)),
      );
    }
  }

  Future<void> _shareHistoryEntry(
    BuildContext context,
    TransferHistoryEntry entry,
  ) async {
    final err = await widget.controller.shareReceivedFile(entry.localPath);
    if (err != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err)),
      );
    }
  }

  Future<void> _promptRenameDevice(
    BuildContext context,
    PairedDevice device,
  ) async {
    final textCtrl = TextEditingController(text: device.name);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Переименовать устройство'),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(
            labelText: 'Название устройства',
          ),
          onSubmitted: (v) => Navigator.of(dialogContext).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Отмена'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(textCtrl.text),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    textCtrl.dispose();
    if (result != null && result.trim().isNotEmpty) {
      await widget.controller.renameDevice(device.id, result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final devices = c.devices;
    final history = c.history;
    final q = _historyQuery.trim().toLowerCase();
    final filteredHistory = q.isEmpty
        ? history
        : history
            .where((h) =>
                h.fileName.toLowerCase().contains(q) ||
                h.peerName.toLowerCase().contains(q))
            .toList();

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(Icons.devices_other_rounded, color: cs.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Сопряжённые устройства',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  height: 1.2,
                                ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            c.presenceStatus == 'online'
                                ? 'Присутствие онлайн — автоприём подключений'
                                : (devices.isEmpty
                                    ? 'После первой передачи устройства сохранятся здесь'
                                    : 'Подключение к каналу присутствия...'),
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(height: 1.3),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                      ),
                      onPressed: () async {
                        await c.startWebRtcPairOnly();
                        widget.onJumpToSend();
                      },
                      icon: const Icon(Icons.add_link_rounded, size: 18),
                      label: const Text('Сопрячь'),
                    ),
                  ],
                ),
                if (devices.isEmpty) ...[
                  const SizedBox(height: 20),
                  Center(
                    child: Column(
                      children: [
                        Icon(
                          Icons.phonelink_setup_rounded,
                          size: 44,
                          color: Theme.of(context).hintColor,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Сопряжённых устройств пока нет',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Отправьте файлы или нажмите «Сопрячь», чтобы соединяться в одно касание без QR.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  const SizedBox(height: 14),
                  for (var i = 0; i < devices.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 22,
                        color: isDark ? AppTheme.border : AppTheme.lightBorder,
                      ),
                    _PairedDeviceRow(
                      device: devices[i],
                      isOnline: c.isDeviceOnline(devices[i]),
                      lastSeenText: _formatTime(devices[i].lastSeenMs),
                      onConnect: () {
                        c.connectToPairedDevice(devices[i]);
                        widget.onJumpToSend();
                      },
                      onRename: () => _promptRenameDevice(context, devices[i]),
                      onForget: () => c.forgetDevice(devices[i].id),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading:
                const Icon(Icons.folder_open_rounded, color: AppTheme.amber),
            title: const Text('Папка сохранения'),
            subtitle: Text(
              c.saveDirectoryDisplay,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: !PlatformInfo.isWeb
                ? OutlinedButton.icon(
                    onPressed: () async {
                      final err = await c
                          .openReceivedFolder(c.saveDirectoryDisplay);
                      if (err != null && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(err)),
                        );
                      }
                    },
                    icon: const Icon(Icons.folder_open_rounded, size: 18),
                    label: const Text('Открыть'),
                  )
                : null,
          ),
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('История передач',
                style: Theme.of(context).textTheme.titleSmall),
            if (history.isNotEmpty)
              TextButton(
                onPressed: () {
                  _searchController.clear();
                  setState(() => _historyQuery = '');
                  c.clearHistory();
                },
                child: const Text('Очистить'),
              ),
          ],
        ),
        if (history.length >= 3) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _searchController,
            decoration: InputDecoration(
              hintText: 'Поиск по имени файла или устройству...',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              isDense: true,
              suffixIcon: _historyQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _historyQuery = '');
                      },
                    )
                  : null,
            ),
            onChanged: (val) => setState(() => _historyQuery = val),
          ),
        ],
        const SizedBox(height: 8),
        if (history.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'Передач пока не было',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
          )
        else if (filteredHistory.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: Text(
                  'По запросу «$_historyQuery» ничего не найдено',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
          )
        else
          Card(
            child: Column(
              children: [
                for (var i = 0; i < filteredHistory.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      color: isDark ? AppTheme.border : AppTheme.lightBorder,
                    ),
                  _HistoryRow(
                    entry: filteredHistory[i],
                    onTapOpen: () =>
                        _openHistoryEntry(context, filteredHistory[i]),
                    onTapOpenFolder: () =>
                        _openHistoryFolder(context, filteredHistory[i]),
                    onTapShare: () =>
                        _shareHistoryEntry(context, filteredHistory[i]),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  String _formatTime(int ms) {
    if (ms <= 0) return 'недавно';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.day.toString().padLeft(2, '0')}.${dt.month.toString().padLeft(2, '0')} $hh:$mm';
  }
}

class _PairedDeviceRow extends StatelessWidget {
  const _PairedDeviceRow({
    required this.device,
    required this.isOnline,
    required this.lastSeenText,
    required this.onConnect,
    required this.onRename,
    required this.onForget,
  });

  final PairedDevice device;
  final bool isOnline;
  final String lastSeenText;
  final VoidCallback onConnect;
  final VoidCallback onRename;
  final VoidCallback onForget;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final statusColor =
        isOnline ? AppTheme.success : Theme.of(context).hintColor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            CircleAvatar(
              backgroundColor:
                  (isOnline ? AppTheme.success : cs.primary).withValues(alpha: 0.14),
              child: Icon(
                deviceIconForName(device.name),
                color: isOnline ? AppTheme.success : cs.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          device.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          isOnline ? 'В сети' : 'Офлайн',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: statusColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Последний контакт: $lastSeenText',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Переименовать',
              onPressed: onRename,
              icon: const Icon(Icons.edit_outlined, size: 20),
            ),
            IconButton(
              tooltip: 'Забыть устройство',
              onPressed: onForget,
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ElevatedButton.icon(
          onPressed: onConnect,
          icon: const Icon(Icons.link_rounded, size: 18),
          label: const Text('Подключиться'),
        ),
      ],
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    required this.entry,
    required this.onTapOpen,
    required this.onTapOpenFolder,
    required this.onTapShare,
  });

  final TransferHistoryEntry entry;
  final VoidCallback onTapOpen;
  final VoidCallback onTapOpenFolder;
  final VoidCallback onTapShare;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isSent = entry.direction == TransferDirection.sent;
    final canOpen = !isSent &&
        entry.success &&
        entry.localPath != null &&
        entry.localPath!.isNotEmpty;
    final preview = (canOpen && entry.localPath != null)
        ? PlatformInfo.buildImagePreview(entry.localPath!, size: 40)
        : null;
    final color = entry.success ? AppTheme.success : AppTheme.danger;
    final timeStr =
        '${entry.timestamp.hour.toString().padLeft(2, '0')}:${entry.timestamp.minute.toString().padLeft(2, '0')}';

    return InkWell(
      onTap: canOpen ? onTapOpen : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            if (preview != null)
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => showImagePreviewDialog(
                  context,
                  title: entry.fileName,
                  path: entry.localPath!,
                  onOpenFile: onTapOpen,
                  onOpenFolder: onTapOpenFolder,
                  onShare: onTapShare,
                ),
                child: preview,
              )
            else
              CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.14),
                child: Icon(
                  entry.localPath != null
                      ? fileIconForName(entry.fileName)
                      : (isSent
                          ? Icons.north_east_rounded
                          : Icons.south_west_rounded),
                  color: color,
                ),
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: canOpen ? cs.primary : null,
                      decoration: canOpen ? TextDecoration.underline : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${isSent ? "Отправлено" : "Принято"} • ${formatBytes(entry.sizeBytes)} • ${entry.peerName}'
                    '${entry.errorMessage != null ? "\n${entry.errorMessage}" : ""}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(timeStr, style: Theme.of(context).textTheme.bodySmall),
                if (canOpen) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (PlatformInfo.supportsNativeShareFile) ...[
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                          tooltip: 'Поделиться',
                          onPressed: onTapShare,
                          icon: Icon(
                            Icons.share_rounded,
                            size: 16,
                            color: cs.primary,
                          ),
                        ),
                        const SizedBox(width: 2),
                      ],
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        tooltip: 'Открыть папку с файлом',
                        onPressed: onTapOpenFolder,
                        icon: Icon(
                          Icons.folder_open_rounded,
                          size: 18,
                          color: cs.primary,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
