import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_version.dart';
import '../../core/platform/platform_info.dart';
import '../../core/storage/paired_devices_store.dart';
import '../../state/luch_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/file_visuals.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.controller});

  final LuchController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _serverController;

  @override
  void initState() {
    super.initState();
    _nameController =
        TextEditingController(text: widget.controller.settings.deviceName);
    _serverController =
        TextEditingController(text: widget.controller.settings.serverOrigin);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _serverController.dispose();
    super.dispose();
  }

  Future<void> _pickSaveFolder() async {
    final uri = await FilePicker.pickDirectory(
      dialogTitle: 'Выберите папку для сохранения файлов',
    );
    if (uri == null) return;
    final path = uri.scheme == 'file' ? uri.toFilePath() : uri.toString();
    if (path.isNotEmpty) {
      await widget.controller.updateSettings(customSaveDirectory: path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final s = c.settings;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Устройство и внешний вид',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _nameController,
                        decoration: const InputDecoration(
                          labelText: 'Имя устройства',
                        ),
                        onSubmitted: (v) =>
                            c.updateSettings(deviceName: v),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton(
                      onPressed: () {
                        c.updateSettings(deviceName: _nameController.text);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Имя сохранено')),
                        );
                      },
                      child: const Text('Сохранить'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text('Тема оформления',
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 8),
                SegmentedButton<AppThemePreference>(
                  segments: const [
                    ButtonSegment(
                      value: AppThemePreference.system,
                      label: Text('Система'),
                    ),
                    ButtonSegment(
                      value: AppThemePreference.dark,
                      label: Text('Тёмная'),
                    ),
                    ButtonSegment(
                      value: AppThemePreference.light,
                      label: Text('Светлая'),
                    ),
                  ],
                  selected: {s.theme},
                  onSelectionChanged: (sel) =>
                      c.updateSettings(theme: sel.first),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('Принимать файлы автоматически'),
                subtitle: const Text(
                  'Подключения от сопряжённых устройств принимаются автоматически; эта настройка также включает автоприём файлов',
                ),
                value: s.autoAccept,
                onChanged: (val) => c.updateSettings(autoAccept: val),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('Автокопировать входящий текст'),
                subtitle: const Text(
                  'Сразу помещать полученный текст или ссылку в буфер обмена',
                ),
                value: s.autoCopyText,
                onChanged: (val) => c.updateSettings(autoCopyText: val),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: const Text('Папка сохранения'),
                subtitle: Text(c.saveDirectoryDisplay),
                trailing: PlatformInfo.isWeb
                    ? null
                    : Wrap(
                        spacing: 6,
                        children: [
                          OutlinedButton(
                            onPressed: _pickSaveFolder,
                            child: const Text('Выбрать'),
                          ),
                          if (s.customSaveDirectory != null)
                            IconButton(
                              tooltip: 'Сбросить',
                              onPressed: () => c.updateSettings(
                                clearCustomSaveDirectory: true,
                              ),
                              icon: const Icon(Icons.restart_alt_rounded),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Сервер сигналинга и TURN',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  'Используется только для знакомства устройств по QR и ретрансляции при строгом NAT. Активно ICE-серверов: ${c.iceServersCount}.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _serverController,
                  decoration: const InputDecoration(
                    labelText: 'URL сервера «Луч»',
                    hintText: LuchSettings.defaultServerOrigin,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    ElevatedButton(
                      onPressed: () async {
                        await c.updateSettings(
                            serverOrigin: _serverController.text);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Сервер обновлён (ICE: ${c.iceServersCount})',
                              ),
                            ),
                          );
                        }
                      },
                      child: const Text('Применить и проверить'),
                    ),
                    OutlinedButton(
                      onPressed: () {
                        _serverController.text =
                            LuchSettings.defaultServerOrigin;
                        c.updateSettings(
                            serverOrigin: LuchSettings.defaultServerOrigin);
                      },
                      child: const Text('По умолчанию'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (c.devices.isNotEmpty) ...[
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.delete_sweep_outlined),
              title: const Text('Очистить сопряжённые устройства'),
              subtitle: Text('Сохранено устройств: ${c.devices.length}'),
              trailing: TextButton(
                onPressed: c.clearAllDevices,
                child: const Text('Очистить'),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: Icon(Icons.download_for_offline_outlined,
                color: Theme.of(context).colorScheme.primary),
            title: const Text('Установщики «Луч» для всех ОС'),
            subtitle: Text(
              luchDownloadForOsKey(PlatformInfo.hostOsKey) != null
                  ? 'Ваша система: ${luchDownloadForOsKey(PlatformInfo.hostOsKey)!.title}'
                  : 'Android, macOS, Windows, Linux и iOS',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => showDownloadsDialog(
              context,
              serverOrigin: c.settings.serverOrigin,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: const Icon(Icons.info_outline_rounded),
            title: const Text('О приложении «Луч»'),
            subtitle: Text(
              c.availableUpdateVersion != null
                  ? 'Версия сборки: $luchAppVersion (build $luchAppBuildNumber) • Доступна v${c.availableUpdateVersion}'
                  : 'Версия сборки: $luchAppVersion (build $luchAppBuildNumber)',
            ),
            trailing: c.availableUpdateVersion != null
                ? Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppTheme.success.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'Обновление',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.success,
                      ),
                    ),
                  )
                : const Icon(Icons.chevron_right_rounded),
            onTap: () => _showAboutReleasesDialog(context),
          ),
        ),
      ],
    );
  }

  void _showAboutReleasesDialog(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = widget.controller;
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AnimatedBuilder(
          animation: c,
          builder: (_, _) => AlertDialog(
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
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'О приложении «Луч»',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Версия $luchAppVersion (build $luchAppBuildNumber)',
                        style: Theme.of(dialogContext).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (c.updateStatusMessage != null) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: (c.availableUpdateVersion != null
                                  ? AppTheme.success
                                  : cs.primary)
                              .withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                c.updateStatusMessage!,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700),
                              ),
                            ),
                            if (c.availableUpdateVersion != null)
                              TextButton(
                                onPressed: c.isDownloadingUpdate
                                    ? null
                                    : () async {
                                        final err =
                                            await c.downloadOrOpenUpdate();
                                        if (err != null && dialogContext.mounted) {
                                          ScaffoldMessenger.of(dialogContext)
                                              .showSnackBar(
                                            SnackBar(content: Text(err)),
                                          );
                                        }
                                      },
                                child: Text(
                                  PlatformInfo.hostOsKey == 'android' &&
                                          !PlatformInfo.isWeb
                                      ? 'Установить'
                                      : 'Скачать',
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (c.isDownloadingUpdate ||
                        c.updateDownloadStatus != null) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (c.isDownloadingUpdate)
                              LinearProgressIndicator(
                                value: c.updateDownloadProgress,
                              ),
                            if (c.updateDownloadStatus != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                c.updateDownloadStatus!,
                                style:
                                    Theme.of(dialogContext).textTheme.bodySmall,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    Text(
                      'История релизов',
                      style: Theme.of(dialogContext)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 12),
                    for (var i = 0; i < luchReleaseHistory.length; i++) ...[
                      if (i > 0) const Divider(height: 22),
                      _ReleaseNoteCard(
                        note: luchReleaseHistory[i],
                        isCurrent: i == 0,
                        accentColor: cs.primary,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton.icon(
                onPressed: c.checkingUpdates
                    ? null
                    : () => c.checkForUpdates(silent: false),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(c.checkingUpdates
                    ? 'Проверка...'
                    : 'Проверить обновления'),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Закрыть'),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ReleaseNoteCard extends StatelessWidget {
  const _ReleaseNoteCard({
    required this.note,
    required this.isCurrent,
    required this.accentColor,
  });

  final LuchReleaseNote note;
  final bool isCurrent;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: (isCurrent ? accentColor : Theme.of(context).hintColor)
                    .withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'v${note.version}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: isCurrent ? accentColor : null,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'build ${note.buildNumber} • ${note.date}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (final change in note.changes)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('• '),
                Expanded(
                  child: Text(
                    change,
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(height: 1.35),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
