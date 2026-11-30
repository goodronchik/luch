import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:luch/core/app_version.dart';
import 'package:luch/core/platform/file_io_adapter.dart';
import 'package:luch/core/protocol/transfer_models.dart';
import 'package:luch/core/storage/paired_devices_store.dart';
import 'package:luch/main.dart';
import 'package:luch/state/luch_controller.dart';
import 'package:luch/ui/screens/home_screen.dart';
import 'package:luch/ui/screens/settings_screen.dart';
import 'package:luch/ui/widgets/file_visuals.dart';
import 'package:luch/ui/widgets/transfer_progress_tile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('LuchApp renders 4 navigation tabs and build version', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const LuchApp());
    await tester.pump();

    expect(find.text('Луч'), findsOneWidget);
    expect(find.text('Отправить'), findsOneWidget);
    expect(find.text('Принять'), findsOneWidget);
    expect(find.text('Устройства'), findsOneWidget);
    expect(find.text('Настройки'), findsOneWidget);

    await tester.tap(find.text('Настройки'));
    await tester.pumpAndSettle();
    await tester.drag(
      find.descendant(
        of: find.byType(SettingsScreen),
        matching: find.byType(ListView),
      ),
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Версия сборки: $luchAppVersion (build $luchAppBuildNumber)'),
      findsOneWidget,
    );

    await tester.tap(find.text('О приложении «Луч»'));
    await tester.pumpAndSettle();
    expect(find.text('История релизов'), findsOneWidget);
    expect(find.text('v$luchAppVersion'), findsOneWidget);
    await tester.tap(find.text('Закрыть'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Принять'));
    await tester.pumpAndSettle();
    final qrField = tester.widget<TextField>(find.byType(TextField));
    expect(qrField.controller?.text, isEmpty);
  });

  testWidgets('Deep link switches HomeScreen to Receive tab', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = LuchController();
    await tester.pumpWidget(MaterialApp(home: HomeScreen(controller: controller)));
    await tester.runAsync(() async {
      await controller.initialize();
      await controller.handleIncomingLink('https://main.lolkas.ru/luch/#p=invalid');
    });
    await tester.pump();

    // Automatically switched to Receive tab.
    expect(find.byType(TextField), findsOneWidget);
    controller.dispose();
  });

  testWidgets(
      'TransferProgressTile opens file on row tap and folder on folder button tap',
      (tester) async {
    var openedFile = false;
    var openedFolder = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TransferProgressTile(
            progress: const TransferProgress(
              transferId: 't1',
              fileName: 'photo.jpg',
              bytesTransferred: 1024,
              totalBytes: 1024,
              speedBytesPerSec: 0,
              direction: TransferDirection.received,
              status: TransferStatus.completed,
              savedPath: '/tmp/photo.jpg',
            ),
            onTapOpen: () => openedFile = true,
            onTapOpenFolder: () => openedFolder = true,
          ),
        ),
      ),
    );

    await tester.tap(find.byIcon(Icons.folder_open_rounded));
    await tester.pump();
    expect(openedFolder, isTrue);
    expect(openedFile, isFalse);

    await tester.tap(find.text('photo.jpg'));
    await tester.pump();
    expect(openedFile, isTrue);
  });

  testWidgets('Incoming text share switches to Send tab and populates draft',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = LuchController();
    await tester.pumpWidget(MaterialApp(home: HomeScreen(controller: controller)));
    await tester.runAsync(() async {
      await controller.initialize();
      await controller.handleIncomingLink('https://main.lolkas.ru/luch/#p=invalid');
    });
    await tester.pump();

    await tester.runAsync(() async {
      await controller.handleIncomingShare(
        const IncomingSharePayload(text: 'https://example.com/shared'),
      );
    });
    await tester.pump();

    expect(find.text('Отправить по QR'), findsOneWidget);
    expect(controller.draftText, 'https://example.com/shared');
    expect(deviceIconForName('Pixel (Android)'), Icons.smartphone_rounded);
    expect(fileIconForName('app-release.apk'), Icons.apps_rounded);
    expect(formatEta(10 * 1024 * 1024, 1024 * 1024), '~10 сек');
    controller.dispose();
  });

  test('History persists across LuchPreferencesStore saves and directory scan preserves paths',
      () async {
    SharedPreferences.setMockInitialValues({});
    final store = LuchPreferencesStore();
    final now = DateTime.fromMillisecondsSinceEpoch(1795900000000);
    await store.saveHistory([
      TransferHistoryEntry(
        id: 'h1',
        fileName: 'report.pdf',
        sizeBytes: 4096,
        direction: TransferDirection.received,
        peerName: 'MacBook',
        timestamp: now,
        success: true,
        localPath: '/tmp/report.pdf',
      ),
    ]);
    final loaded = await store.loadHistory();
    expect(loaded.length, 1);
    expect(loaded.first.fileName, 'report.pdf');
    expect(loaded.first.localPath, '/tmp/report.pdf');

    final tmpDir = await Directory.systemTemp.createTemp('luch_dir_test_');
    try {
      final sub = Directory('${tmpDir.path}/photos')..createSync();
      File('${tmpDir.path}/readme.txt').writeAsStringSync('hi');
      File('${sub.path}/img.png').writeAsBytesSync([1, 2, 3]);

      final sources = await PlatformFileStorage.sourcesFromDirectoryPath(tmpDir.path);
      final rels = sources.map((s) => s.relativePath).toSet();
      expect(sources.length, 2);
      expect(rels.any((r) => r != null && r.endsWith('/readme.txt')), isTrue);
      expect(rels.any((r) => r != null && r.endsWith('/photos/img.png')), isTrue);
    } finally {
      await tmpDir.delete(recursive: true);
    }

    final macDl = luchDownloadForOsKey('macos');
    expect(macDl?.urlForOrigin('https://main.lolkas.ru/luch/'),
        'https://main.lolkas.ru/luch/downloads/Luch-macOS.dmg');
    expect(luchDownloadForOsKey('android')?.filename, 'Luch-Android.apk');
    expect(luchDownloadForOsKey('android')?.urlForOrigin('https://main.lolkas.ru/luch'),
        'https://main.lolkas.ru/luch-dl/Luch-Android.apk');
  });
}
