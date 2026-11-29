/// Single source of truth for application build version and in-app changelog.
/// Versioning rules:
/// - Minimal fixes: append letter (`0.0.2a`, `0.0.2b`, `0.0.2c`, ...) and increment `buildNumber`.
/// - Regular fixes/releases: increment patch digit (`0.0.1`, `0.0.2`, `0.0.3`, ...) and increment `buildNumber`.
/// - Big features/releases: increment minor digit (`0.1.0`, `0.2.0`, `0.3.0`, ...) and increment `buildNumber`.
/// Keep `pubspec.yaml` (`<semver>+<buildNumber>`) and `CHANGELOG.md` in sync.
const String luchAppVersion = '0.0.4';
const String luchSemver = '0.0.4';
const int luchAppBuildNumber = 4;
const String luchFullVersion = '$luchAppVersion+$luchAppBuildNumber';

class LuchReleaseNote {
  const LuchReleaseNote({
    required this.version,
    required this.buildNumber,
    required this.date,
    required this.changes,
  });

  final String version;
  final int buildNumber;
  final String date;
  final List<String> changes;
}

const List<LuchReleaseNote> luchReleaseHistory = [
  LuchReleaseNote(
    version: '0.0.4',
    buildNumber: 4,
    date: '29.11.2026',
    changes: [
      'Исправлен автоприём подключений от сопряжённых устройств: запрос сопряжения больше не всплывает повторно, кроме активной передачи файла.',
      'Кнопка справа от принятого файла теперь со значком папки и открывает папку загрузки (а нажатие на сам файл по-прежнему открывает файл).',
      'Пункт «О приложении «Луч»» в настройках стал кликабельным и показывает историю изменений по всем релизам.',
    ],
  ),
  LuchReleaseNote(
    version: '0.0.3',
    buildNumber: 3,
    date: '27.11.2026',
    changes: [
      'Добавлен перехват QR-ссылок (Android App Links + luch://): сканирование QR-кода сразу открывает приложение и переходит на вкладку «Принять».',
      'Настроена постоянная релизная подпись Android APK и assetlinks.json для мгновенного запуска без выбора браузера.',
    ],
  ),
  LuchReleaseNote(
    version: '0.0.2a',
    buildNumber: 2,
    date: '27.11.2026',
    changes: [
      'Новая иконка приложения (ноутбук и смартфон с лучом) для всех платформ и PWA.',
      'Введена схема версионирования с буквенными минор-фиксами (0.0.2a, 0.0.2b, ...).',
    ],
  ),
  LuchReleaseNote(
    version: '0.0.1',
    buildNumber: 1,
    date: '27.11.2026',
    changes: [
      'Первая единая сборка Web PWA, Android, iOS, macOS, Windows и Linux с WebRTC и локальным Wi-Fi режимом.',
      'Добавлено открытие принятых файлов по нажатию, очистка поля QR после подключения и отображение версии сборки.',
      'Исправлена вёрстка и перенос шрифтов в списке устройств на Android.',
    ],
  ),
];
