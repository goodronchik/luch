import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/file_io_adapter.dart';
import '../../core/platform/lan_discovery.dart';
import '../../core/platform/platform_info.dart';
import '../../core/protocol/transfer_models.dart';
import '../../core/storage/paired_devices_store.dart';
import '../../core/webrtc/transfer_protocol.dart';
import '../../state/luch_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/file_visuals.dart';
import '../widgets/qr_session_card.dart';
import '../widgets/transfer_progress_tile.dart';

class SendScreen extends StatefulWidget {
  const SendScreen({super.key, required this.controller});

  final LuchController controller;

  @override
  State<SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends State<SendScreen> {
  final TextEditingController _textController = TextEditingController();
  bool _isDragging = false;

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _pickFiles() async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: 'Выберите файлы для отправки',
    );
    if (picked.isEmpty) return;
    final sources = await PlatformFileStorage.sourcesFromPlatformFiles(picked);
    if (sources.isNotEmpty) {
      await widget.controller.addOutgoingSources(sources);
    }
  }

  Future<void> _pickFolder() async {
    final uri = await FilePicker.pickDirectory(
      dialogTitle: 'Выберите папку для отправки',
    );
    if (uri == null) return;
    final dirPath = uri.scheme == 'file' ? uri.toFilePath() : uri.toString();
    if (dirPath.isEmpty) return;
    await widget.controller.addDirectoryPath(dirPath);
  }

  Future<void> _pasteClipboardIntoSend() async {
    final msg = await widget.controller.pasteFromClipboard();
    if (msg != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _pasteFromClipboard({required bool sendImmediately}) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Буфер обмена пуст')),
        );
      }
      return;
    }
    _textController.text = text;
    widget.controller.setDraftText(text);
    if (sendImmediately) {
      await widget.controller.startWebRtcSendText();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final files = c.queuedFiles;
    final totalSize = files.fold<int>(0, (sum, f) => sum + f.size);
    final sendProgress = c.transfers
        .where((t) => t.direction == TransferDirection.sent)
        .toList();

    if (_textController.text != c.draftText) {
      _textController.text = c.draftText;
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyV, meta: true): () =>
            unawaited(_pasteClipboardIntoSend()),
        const SingleActivator(LogicalKeyboardKey.keyV, control: true): () =>
            unawaited(_pasteClipboardIntoSend()),
      },
      child: Focus(
        autofocus: false,
        child: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (c.phase == WebRtcPhase.waiting && c.activePairUrl != null) ...[
          QrSessionCard(
            title: 'Покажите QR получателю',
            subtitle: c.sendMode == SendContentMode.text
                ? 'Текст (${c.draftText.trim().length} симв.)'
                : 'Файлов: ${files.length} • ${formatBytes(totalSize)}',
            qrUrl: c.activePairUrl!,
            manualCode: c.activeManualCode,
            expiresAtMs: c.expiresAtMs,
            hintText:
                'Наведите камеру второго устройства или откройте ссылку в браузере. Данные пойдут напрямую по WebRTC с проверкой SHA-256.',
            onStop: c.resetWebRtcSession,
          ),
          const SizedBox(height: 16),
        ] else if (c.phase == WebRtcPhase.connecting) ...[
          _ConnectionBanner(
            title: 'Устанавливаем прямое соединение...',
            subtitle: c.peerName ?? 'Обмен ключами и проверка канала',
            onCancel: c.resetWebRtcSession,
          ),
          const SizedBox(height: 16),
        ] else if (c.phase == WebRtcPhase.connected ||
            c.phase == WebRtcPhase.transferring ||
            c.phase == WebRtcPhase.done) ...[
          _ActiveSessionBanner(
            controller: c,
            onPickMoreFiles: () async {
              final picked = await FilePicker.pickFiles(
                dialogTitle: 'Отправить ещё файлы',
              );
              if (picked.isEmpty) return;
              final sources =
                  await PlatformFileStorage.sourcesFromPlatformFiles(picked);
              if (sources.isNotEmpty) {
                await c.sendFilesInActiveSession(sources);
              }
            },
          ),
          const SizedBox(height: 16),
        ],
        if (c.phase == WebRtcPhase.idle || c.phase == WebRtcPhase.error) ...[
          SegmentedButton<SendContentMode>(
            segments: const [
              ButtonSegment(
                value: SendContentMode.files,
                icon: Icon(Icons.insert_drive_file_outlined),
                label: Text('Файлы'),
              ),
              ButtonSegment(
                value: SendContentMode.text,
                icon: Icon(Icons.notes_rounded),
                label: Text('Текст'),
              ),
            ],
            selected: {c.sendMode},
            onSelectionChanged: (sel) => c.setSendMode(sel.first),
          ),
          const SizedBox(height: 16),
          if (c.sendMode == SendContentMode.files)
            DropTarget(
              enable: PlatformInfo.isDesktopNative || PlatformInfo.isWeb,
              onDragEntered: (_) => setState(() => _isDragging = true),
              onDragExited: (_) => setState(() => _isDragging = false),
              onDragDone: (details) async {
                setState(() => _isDragging = false);
                final sources =
                    await PlatformFileStorage.sourcesFromDropFiles(details.files);
                if (sources.isNotEmpty) {
                  await c.addOutgoingSources(sources);
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: _isDragging
                      ? cs.primary.withValues(alpha: 0.12)
                      : (isDark ? AppTheme.surface : AppTheme.lightSurface),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _isDragging
                        ? cs.primary
                        : (isDark ? AppTheme.border : AppTheme.lightBorder),
                    width: _isDragging ? 2 : 1,
                  ),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: cs.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(
                        Icons.cloud_upload_outlined,
                        size: 30,
                        color: cs.primary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      PlatformInfo.isDesktopNative || PlatformInfo.isWeb
                          ? 'Добавить файлы'
                          : 'Выберите файлы для отправки',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Файлы пойдут напрямую по WebRTC с проверкой SHA-256 — через любые сети или локально.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      alignment: WrapAlignment.center,
                      children: [
                        ElevatedButton.icon(
                          onPressed: _pickFiles,
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Выбрать файлы'),
                        ),
                        if (!PlatformInfo.isWeb)
                          OutlinedButton.icon(
                            onPressed: _pickFolder,
                            icon: const Icon(Icons.create_new_folder_outlined),
                            label: const Text('Выбрать папку'),
                          ),
                        if (PlatformInfo.isDesktopNative)
                          OutlinedButton.icon(
                            onPressed: _pasteClipboardIntoSend,
                            icon: const Icon(Icons.content_paste_rounded),
                            label: const Text('Из буфера'),
                          ),
                        if (files.isEmpty)
                          OutlinedButton.icon(
                            onPressed: c.startWebRtcPairOnly,
                            icon: const Icon(Icons.qr_code_2_rounded),
                            label: const Text('Сопрячь (QR)'),
                          ),
                        if (files.isNotEmpty)
                          FilledButton.tonalIcon(
                            onPressed: c.startWebRtcSendFiles,
                            icon: const Icon(Icons.qr_code_rounded),
                            label: const Text('Показать QR (WebRTC)'),
                          ),
                        if (files.isNotEmpty && c.supportsLocalLan)
                          OutlinedButton.icon(
                            onPressed: c.isLanSending
                                ? c.stopLanServer
                                : c.startLanSend,
                            icon: const Icon(Icons.wifi_rounded),
                            label: Text(
                              c.isLanSending ? 'Стоп Wi-Fi' : 'Только по Wi-Fi',
                            ),
                          ),
                        if (files.isNotEmpty)
                          TextButton.icon(
                            onPressed: c.clearQueuedFiles,
                            icon: const Icon(Icons.delete_outline_rounded),
                            label: const Text('Очистить'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            )
          else
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Отправить текст или ссылку',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _textController,
                      maxLines: 6,
                      maxLength: luchMaxTextLength,
                      decoration: const InputDecoration(
                        hintText: 'Вставьте заметку, пароль, ссылку или текст...',
                      ),
                      onChanged: c.setDraftText,
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        ElevatedButton.icon(
                          onPressed: c.startWebRtcSendText,
                          icon: const Icon(Icons.qr_code_rounded),
                          label: const Text('Отправить по QR'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: () =>
                              _pasteFromClipboard(sendImmediately: true),
                          icon: const Icon(Icons.content_paste_go_rounded),
                          label: const Text('Вставить и отправить'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              _pasteFromClipboard(sendImmediately: false),
                          icon: const Icon(Icons.content_paste_rounded),
                          label: const Text('Вставить'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (c.devices.isNotEmpty || c.lanPeers.isNotEmpty || c.supportsLocalLan) ...[
            const SizedBox(height: 14),
            _QuickSendDevicesBar(
              devices: c.devices,
              lanPeers: c.lanPeers,
              isOnline: c.isDeviceOnline,
              isLanOnline: (d) => c.matchingLanPeer(d) != null,
              isScanning: c.isLanScanning,
              canScanLan: c.supportsLocalLan,
              onScanLan: c.scanLanNetwork,
              hasPayload: (c.sendMode == SendContentMode.files &&
                      files.isNotEmpty) ||
                  (c.sendMode == SendContentMode.text &&
                      c.draftText.trim().isNotEmpty),
              onTapDevice: c.connectToPairedDevice,
              onDropToDevice: c.sendDropFilesToDevice,
              onTapLanPeer: c.pairOrSendLanPeer,
              onDropToLanPeer: c.sendDropFilesToLanPeer,
            ),
          ],
        ],
        if (c.isLanSending && c.activeLanQrUrl != null) ...[
          const SizedBox(height: 16),
          QrSessionCard(
            title: 'Локальная Wi-Fi раздача (без интернета)',
            subtitle: 'Файлов: ${files.length} • ${formatBytes(totalSize)}',
            qrUrl: c.activeLanQrUrl!,
            interfaces: c.lanInterfaces,
            selectedInterface: c.selectedLanInterface,
            onSelectInterface: c.selectLanInterface,
            hintText:
                'Работает внутри одной сети Wi-Fi даже без интернета (через «Луч» или обычный браузер).',
            onStop: c.stopLanServer,
          ),
        ],
        if (c.statusError != null) ...[
          const SizedBox(height: 14),
          _StatusBanner(
            message: c.statusError!,
            isError: true,
            onDismiss: c.clearStatusMessages,
            actionLabel: c.phase == WebRtcPhase.error ? 'Повторить' : null,
            onAction: c.phase == WebRtcPhase.error
                ? () {
                    if (c.sendMode == SendContentMode.text &&
                        c.draftText.trim().isNotEmpty) {
                      c.startWebRtcSendText();
                    } else if (c.queuedFiles.isNotEmpty) {
                      c.startWebRtcSendFiles();
                    } else {
                      c.startWebRtcPairOnly();
                    }
                  }
                : null,
          ),
        ],
        if (c.notice != null) ...[
          const SizedBox(height: 14),
          _StatusBanner(
            message: c.notice!,
            isError: false,
            onDismiss: c.clearStatusMessages,
          ),
        ],
        if (files.isNotEmpty && c.sendMode == SendContentMode.files) ...[
          const SizedBox(height: 18),
          Text(
            'В очереди: ${files.length} файл. (${formatBytes(totalSize)})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                for (var i = 0; i < files.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      color: isDark ? AppTheme.border : AppTheme.lightBorder,
                    ),
                  ListTile(
                    leading: Icon(fileIconForName(files[i].name),
                        color: cs.primary),
                    title: Text(
                      files[i].name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      files[i].relativePath != null
                          ? '${files[i].relativePath} • ${formatBytes(files[i].size)}'
                          : formatBytes(files[i].size),
                    ),
                    trailing: IconButton(
                      tooltip: 'Удалить',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => c.removeQueuedFile(files[i].id),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (sendProgress.isNotEmpty) ...[
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Прогресс отправки',
                  style: Theme.of(context).textTheme.titleSmall),
              TextButton(
                onPressed: c.clearCompletedTransfers,
                child: const Text('Скрыть завершённые'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final item in sendProgress) TransferProgressTile(progress: item),
        ],
      ],
        ),
      ),
    );
  }
}

class _ConnectionBanner extends StatelessWidget {
  const _ConnectionBanner({
    required this.title,
    required this.subtitle,
    required this.onCancel,
  });

  final String title;
  final String subtitle;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            TextButton(onPressed: onCancel, child: const Text('Отменить')),
          ],
        ),
      ),
    );
  }
}

class _ActiveSessionBanner extends StatelessWidget {
  const _ActiveSessionBanner({
    required this.controller,
    required this.onPickMoreFiles,
  });

  final LuchController controller;
  final VoidCallback onPickMoreFiles;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.verified_user_rounded,
                    color: AppTheme.success),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.peerName ?? 'Подключено',
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 16),
                      ),
                      Text(
                        switch (c.phase) {
                          WebRtcPhase.transferring => 'Идёт передача...',
                          WebRtcPhase.done => 'Передача завершена',
                          _ => 'Защищённый канал WebRTC открыт',
                        },
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: c.resetWebRtcSession,
                  child: const Text('Отключиться'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (c.phase == WebRtcPhase.transferring)
                  OutlinedButton.icon(
                    onPressed: c.cancelActiveTransfer,
                    icon: const Icon(Icons.stop_circle_outlined,
                        color: AppTheme.danger),
                    label: const Text('Отменить передачу'),
                  )
                else
                  ElevatedButton.icon(
                    onPressed: onPickMoreFiles,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Отправить ещё файлы'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.message,
    required this.isError,
    required this.onDismiss,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final bool isError;
  final VoidCallback onDismiss;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final color = isError ? AppTheme.danger : AppTheme.success;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Icon(
            isError ? Icons.error_outline_rounded : Icons.check_circle_outline,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(message)),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              child: Text(actionLabel!),
            ),
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}

class _QuickSendDevicesBar extends StatelessWidget {
  const _QuickSendDevicesBar({
    required this.devices,
    required this.lanPeers,
    required this.isOnline,
    required this.isLanOnline,
    required this.isScanning,
    required this.canScanLan,
    required this.onScanLan,
    required this.hasPayload,
    required this.onTapDevice,
    required this.onDropToDevice,
    required this.onTapLanPeer,
    required this.onDropToLanPeer,
  });

  final List<PairedDevice> devices;
  final List<LanPeerInfo> lanPeers;
  final bool Function(PairedDevice device) isOnline;
  final bool Function(PairedDevice device) isLanOnline;
  final bool isScanning;
  final bool canScanLan;
  final VoidCallback onScanLan;
  final bool hasPayload;
  final ValueChanged<PairedDevice> onTapDevice;
  final Future<void> Function(List<dynamic> files, PairedDevice device)
      onDropToDevice;
  final ValueChanged<LanPeerInfo> onTapLanPeer;
  final Future<void> Function(List<dynamic> files, LanPeerInfo peer)
      onDropToLanPeer;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pairedIds = devices.map((d) => d.id).toSet();
    final extraLanPeers = lanPeers
        .where((p) => !pairedIds.contains(p.deviceId) && p.port > 0)
        .toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bolt_rounded, size: 18, color: cs.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    hasPayload
                        ? 'Отправить сразу на устройство'
                        : PlatformInfo.isDesktopNative || PlatformInfo.isWeb
                            ? 'Устройства рядом и сопряжённые (клик или Drop)'
                            : 'Устройства рядом и сопряжённые',
                    style: Theme.of(context)
                        .textTheme
                        .titleSmall
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                if (canScanLan)
                  TextButton.icon(
                    onPressed: isScanning ? null : onScanLan,
                    icon: isScanning
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.radar_rounded, size: 16),
                    label: Text(isScanning ? 'Поиск...' : 'Wi-Fi'),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (devices.isEmpty && extraLanPeers.isEmpty)
              Text(
                'Нажмите «Wi-Fi», чтобы найти устройства в одной сети, или сопрягите по QR.',
                style: Theme.of(context).textTheme.bodySmall,
              )
            else
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final device in devices)
                    _QuickDeviceChip(
                      label: device.name,
                      iconData: deviceIconForName(device.name),
                      online: isOnline(device),
                      badgeText: isLanOnline(device) ? 'Wi-Fi' : null,
                      isDark: isDark,
                      onTap: () => onTapDevice(device),
                      onDropFiles: (files) => onDropToDevice(files, device),
                    ),
                  for (final peer in extraLanPeers)
                    _QuickDeviceChip(
                      label: peer.deviceName,
                      iconData:
                          deviceIconForName('${peer.deviceName} ${peer.osKey}'),
                      online: true,
                      badgeText: 'Wi-Fi',
                      isDark: isDark,
                      onTap: () => onTapLanPeer(peer),
                      onDropFiles: (files) => onDropToLanPeer(files, peer),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _QuickDeviceChip extends StatefulWidget {
  const _QuickDeviceChip({
    required this.label,
    required this.iconData,
    required this.online,
    required this.isDark,
    required this.onTap,
    required this.onDropFiles,
    this.badgeText,
  });

  final String label;
  final IconData iconData;
  final bool online;
  final bool isDark;
  final VoidCallback onTap;
  final Future<void> Function(List<dynamic> files) onDropFiles;
  final String? badgeText;

  @override
  State<_QuickDeviceChip> createState() => _QuickDeviceChipState();
}

class _QuickDeviceChipState extends State<_QuickDeviceChip> {
  bool _dropHover = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final borderColor = _dropHover
        ? cs.primary
        : (widget.online
            ? AppTheme.success.withValues(alpha: 0.55)
            : (widget.isDark ? AppTheme.border : AppTheme.lightBorder));

    return DropTarget(
      enable: PlatformInfo.isDesktopNative || PlatformInfo.isWeb,
      onDragEntered: (_) => setState(() => _dropHover = true),
      onDragExited: (_) => setState(() => _dropHover = false),
      onDragDone: (details) async {
        setState(() => _dropHover = false);
        if (details.files.isNotEmpty) {
          await widget.onDropFiles(details.files);
        }
      },
      child: Material(
        color: _dropHover
            ? cs.primary.withValues(alpha: 0.16)
            : (widget.isDark ? AppTheme.surfaceAlt : AppTheme.lightSurfaceAlt),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: widget.onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: borderColor,
                width: _dropHover ? 2 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  widget.iconData,
                  size: 18,
                  color: widget.online
                      ? cs.primary
                      : Theme.of(context).hintColor,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                if (widget.badgeText != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    widget.badgeText!,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.success,
                    ),
                  ),
                ],
                const SizedBox(width: 8),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: widget.online
                        ? AppTheme.success
                        : Theme.of(context).hintColor,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
