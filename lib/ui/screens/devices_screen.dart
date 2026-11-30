import 'package:material_ui/material_ui.dart';

import '../../core/platform/lan_discovery.dart';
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
                  children: [
                    Icon(Icons.radar_rounded, color: cs.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Поиск в локальной сети (Wi-Fi)',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            c.supportsLocalLan
                                ? 'Находит устройства рядом без интернета и QR — можно сразу зафиксировать имя и отправлять файлы.'
                                : 'Поиск по Wi-Fi доступен в нативных приложениях (Android, macOS, Windows, Linux).',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (c.supportsLocalLan) ...[
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        onPressed: c.isLanScanning ? null : c.scanLanNetwork,
                        icon: c.isLanScanning
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.refresh_rounded, size: 18),
                        label: Text(c.isLanScanning ? 'Поиск...' : 'Сканировать'),
                      ),
                    ],
                  ],
                ),
                if (c.supportsLocalLan) ...[
                  const SizedBox(height: 12),
                  if (c.lanPeers.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppTheme.surfaceAlt
                            : AppTheme.lightSurfaceAlt,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isDark ? AppTheme.border : AppTheme.lightBorder,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.wifi_find_rounded,
                            color: Theme.of(context).hintColor,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Пока никого не видно. Откройте «Луч» на другом устройстве в том же Wi-Fi и нажмите «Сканировать».',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    for (var i = 0; i < c.lanPeers.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 18,
                          color: isDark ? AppTheme.border : AppTheme.lightBorder,
                        ),
                      _LanDiscoveredRow(
                        peer: c.lanPeers[i],
                        alreadySaved: devices
                            .any((d) => d.id == c.lanPeers[i].deviceId),
                        hasPayload: c.queuedFiles.isNotEmpty ||
                            c.draftText.trim().isNotEmpty,
                        onAction: () async {
                          final peer = c.lanPeers[i];
                          final hasPayload = c.queuedFiles.isNotEmpty ||
                              c.draftText.trim().isNotEmpty;
                          final isSaved =
                              devices.any((d) => d.id == peer.deviceId);
                          if (isSaved && !hasPayload) {
                            widget.onJumpToSend();
                            return;
                          }
                          await c.pairOrSendLanPeer(peer);
                          if (hasPayload) {
                            widget.onJumpToSend();
                          }
                        },
                      ),
                    ],
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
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
                      onPressed: () {
                        widget.onJumpToSend();
                        c.startWebRtcPairOnly();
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
                      isLanOnline: c.matchingLanPeer(devices[i]) != null,
                      lastSeenText: _formatTime(devices[i].lastSeenMs),
                      onConnect: () {
                        widget.onJumpToSend();
                        c.connectToPairedDevice(devices[i]);
                      },
                      onRename: () => _promptRenameDevice(context, devices[i]),
                      onToggleLock: () =>
                          c.toggleDeviceNameLock(devices[i].id),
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

class _LanDiscoveredRow extends StatelessWidget {
  const _LanDiscoveredRow({
    required this.peer,
    required this.alreadySaved,
    required this.hasPayload,
    required this.onAction,
  });

  final LanPeerInfo peer;
  final bool alreadySaved;
  final bool hasPayload;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        CircleAvatar(
          backgroundColor: AppTheme.success.withValues(alpha: 0.14),
          child: Icon(
            deviceIconForName('${peer.deviceName} ${peer.osKey}'),
            color: AppTheme.success,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                peer.deviceName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(
                alreadySaved
                    ? '${peer.ipAddress} • Wi-Fi • Сохранено'
                    : '${peer.ipAddress} • Wi-Fi',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        if (hasPayload)
          ElevatedButton.icon(
            onPressed: peer.port > 0 ? onAction : null,
            icon: const Icon(Icons.send_rounded, size: 17),
            label: const Text('Отправить'),
          )
        else if (alreadySaved)
          OutlinedButton.icon(
            onPressed: peer.port > 0 ? onAction : null,
            icon: const Icon(Icons.north_east_rounded, size: 17),
            label: const Text('Отправить...'),
          )
        else
          ElevatedButton.icon(
            onPressed: peer.port > 0 ? onAction : null,
            icon: const Icon(Icons.push_pin_outlined, size: 17),
            label: const Text('Добавить'),
          ),
      ],
    );
  }
}

class _PairedDeviceRow extends StatelessWidget {
  const _PairedDeviceRow({
    required this.device,
    required this.isOnline,
    required this.isLanOnline,
    required this.lastSeenText,
    required this.onConnect,
    required this.onRename,
    required this.onToggleLock,
    required this.onForget,
  });

  final PairedDevice device;
  final bool isOnline;
  final bool isLanOnline;
  final String lastSeenText;
  final VoidCallback onConnect;
  final VoidCallback onRename;
  final VoidCallback onToggleLock;
  final VoidCallback onForget;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final statusColor =
        isOnline ? AppTheme.success : Theme.of(context).hintColor;
    final statusLabel = isLanOnline
        ? 'В сети (Wi-Fi)'
        : (isOnline ? 'В сети' : 'Офлайн');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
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
                  Text(
                    device.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Контакт: $lastSeenText'
                    '${device.lastLanIp != null ? ' • ${device.lastLanIp}' : ''}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 3,
              ),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                statusLabel,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: statusColor,
                ),
              ),
            ),
            if (device.nameLocked) ...[
              const SizedBox(width: 6),
              Icon(
                Icons.push_pin_rounded,
                size: 14,
                color: cs.primary,
              ),
            ],
            const Spacer(),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: device.nameLocked
                  ? 'Имя зафиксировано (нажмите, чтобы открепить)'
                  : 'Зафиксировать имя',
              onPressed: onToggleLock,
              icon: Icon(
                device.nameLocked
                    ? Icons.push_pin_rounded
                    : Icons.push_pin_outlined,
                size: 19,
                color: device.nameLocked ? cs.primary : null,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Переименовать',
              onPressed: onRename,
              icon: const Icon(Icons.edit_outlined, size: 20),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Забыть устройство',
              onPressed: onForget,
              icon: const Icon(Icons.delete_outline_rounded, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ElevatedButton.icon(
          onPressed: onConnect,
          icon: Icon(
            isLanOnline ? Icons.wifi_rounded : Icons.link_rounded,
            size: 18,
          ),
          label: Text(
            isLanOnline ? 'Отправить / Выбрать по Wi-Fi' : 'Подключиться',
          ),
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
