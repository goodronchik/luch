/// Single source of truth for application build version and in-app changelog.
/// Versioning rules:
/// - Minimal fixes: append letter (`0.0.2a`, `0.0.2b`, `0.0.2c`, ...) and increment `buildNumber`.
/// - Regular fixes/releases: increment patch digit (`0.0.1`, `0.0.2`, `0.0.3`, ...) and increment `buildNumber`.
/// - Big features/releases: increment minor digit (`0.1.0`, `0.2.0`, `0.3.0`, ...) and increment `buildNumber`.
/// Keep `pubspec.yaml` (`<semver>+<buildNumber>`) and `CHANGELOG.md` in sync.
const String luchAppVersion = '0.2.0a';
const String luchSemver = '0.2.0';
const int luchAppBuildNumber = 12;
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

class LuchPlatformDownload {
  const LuchPlatformDownload({
    required this.osKey,
    required this.title,
    required this.subtitle,
    required this.filename,
    required this.installTip,
  });

  final String osKey;
  final String title;
  final String subtitle;
  final String filename;
  final String installTip;

  String urlForOrigin(String serverOrigin) {
    var clean = serverOrigin.trim();
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    if (osKey == 'android' && clean.endsWith('/luch')) {
      return '${clean.substring(0, clean.length - 5)}/luch-dl/$filename';
    }
    return '$clean/downloads/$filename';
  }
}

const List<LuchPlatformDownload> luchPlatformDownloads = [
  LuchPlatformDownload(
    osKey: 'android',
    title: 'Android (.apk)',
    subtitle: 'Прямая установка и автооткрытие по QR',
    filename: 'Luch-Android.apk',
    installTip:
        'После загрузки откройте APK из уведомлений и нажмите «Установить».',
  ),
  LuchPlatformDownload(
    osKey: 'macos',
    title: 'macOS (.dmg)',
    subtitle: 'Нативное приложение с меню-баром',
    filename: 'Luch-macOS.dmg',
    installTip:
        'Перетащите «Луч» в «Программы». Если macOS покажет окно Gatekeeper: нажмите «Готово» → Системные настройки → Конфиденциальность и безопасность → «Открыть всё равно».',
  ),
  LuchPlatformDownload(
    osKey: 'windows',
    title: 'Windows (.exe)',
    subtitle: 'Установщик x64 с системным треем',
    filename: 'Luch-Windows-Setup.exe',
    installTip:
        'Запустите Luch-Windows-Setup.exe (если SmartScreen покажет окно: нажмите «Подробнее» → «Выполнить в любом случае»).',
  ),
  LuchPlatformDownload(
    osKey: 'linux',
    title: 'Linux (.deb)',
    subtitle: 'Пакет для Ubuntu / Debian (amd64)',
    filename: 'Luch-Linux-amd64.deb',
    installTip:
        'Установите командой: sudo apt install ./Luch-Linux-amd64.deb',
  ),
  LuchPlatformDownload(
    osKey: 'ios',
    title: 'iOS (.ipa без подписи)',
    subtitle: 'Для AltStore / Sideloadly (или PWA в Safari)',
    filename: 'Luch-iOS-unsigned.ipa',
    installTip:
        'На iPhone можно также нажать в Safari «Поделиться → На экран Домой» для PWA.',
  ),
];

LuchPlatformDownload? luchDownloadForOsKey(String osKey) {
  for (final d in luchPlatformDownloads) {
    if (d.osKey == osKey) return d;
  }
  return null;
}

const List<LuchReleaseNote> luchReleaseHistory = [
  LuchReleaseNote(
    version: '0.2.0a',
    buildNumber: 12,
    date: '30.11.2026',
    changes: [
      'Добавлен таймаут (18 с) для установки WebRTC-канала, чтобы статус «Устанавливаем прямое соединение...» не висел бесконечно; устройства в одном Wi-Fi больше не запускают лишнее WebRTC-подключение при выборе без файлов.',
      'Исправлена вёрстка списка сопряжённых устройств на Android: имя устройства больше не обрезается иконками до 2–3 букв.',
      'В блоке поиска по Wi-Fi вместо непонятной кнопки «Обновить» для уже сохранённых устройств отображается кнопка «Отправить...» и статус «Сохранено» (для новых — «Добавить»).',
    ],
  ),
  LuchReleaseNote(
    version: '0.2.0',
    buildNumber: 11,
    date: '30.11.2026',
    changes: [
      'Автоматическое сканирование устройств в локальной сети (Wi-Fi) по UDP-маякам и прямое сопряжение / отправка файлов и текста без QR-кода и интернета.',
      'Фиксация имён устройств (`nameLocked`) и запоминание последнего LAN-адреса: заданное имя больше не сбрасывается при повторных подключениях, а отправка по Wi-Fi выбирается автоматически, когда устройство рядом.',
      'Исправлена гонка 1-tap подключения (`Код не найден или уже использован`): теперь инициатор сначала создаёт комнату на сервере (`onHosted`), и только потом отправляет вызов второму устройству.',
    ],
  ),
  LuchReleaseNote(
    version: '0.1.2c',
    buildNumber: 10,
    date: '30.11.2026',
    changes: [
      'Исправлена ошибка подтверждения канала за 20 секунд при сопряжении macOS ↔ Android: устранена гонка `didOpenDataChannel` в `flutter_webrtc` и добавлена надёжная повторная отправка DTLS-HMAC рукопожатия (`hello` / `auth` / `auth-ok`).',
    ],
  ),
  LuchReleaseNote(
    version: '0.1.2b',
    buildNumber: 9,
    date: '30.11.2026',
    changes: [
      'Исправлена кнопка «Сопрячь» и подключение к серверу сигналинга: мгновенный переход на экран QR без зависания, автоповтор WebSocket-подключения при сбое и кнопка «Повторить» при ошибке.',
      'Исправлена установка Android APK с сайта: Android App Links больше не перехватывает /luch/download* как QR-ссылку, добавлен отдельный путь /luch-dl/ и корректный MIME-тип .apk на сервере.',
    ],
  ),
  LuchReleaseNote(
    version: '0.1.2a',
    buildNumber: 8,
    date: '30.11.2026',
    changes: [
      'В окно скачивания и на страницу download.html добавлены подсказки по первому запуску на macOS (Gatekeeper: Конфиденциальность и безопасность → «Открыть всё равно») и Windows (SmartScreen).',
    ],
  ),
  LuchReleaseNote(
    version: '0.1.2',
    buildNumber: 7,
    date: '30.11.2026',
    changes: [
      'Прямое скачивание установщиков с нашего сервера (https://main.lolkas.ru/luch/downloads/) и манифест latest.json для всех ОС.',
      'Автоопределение ОС устройства на сайте (Android, macOS, Windows, Linux, iOS) с кнопкой быстрого скачивания и страницей download.html.',
      'Обновление внутри приложения теперь скачивает установщик именно под вашу ОС; на Android APK можно скачать и сразу запустить установку.',
    ],
  ),
  LuchReleaseNote(
    version: '0.1.1',
    buildNumber: 6,
    date: '30.11.2026',
    changes: [
      'История передач сохраняется между запусками приложения (до 100 записей).',
      'Отправка папок целиком с сохранением структуры подпапок (через выбор папки и Drag & Drop на десктопе).',
      'Перетаскивание файлов мышкой прямо на нужное сопряжённое устройство для мгновенной отправки и вставка скриншотов/файлов из буфера по Cmd+V / Ctrl+V.',
      'Полноэкранный просмотр принятых фото с масштабированием и виброотклик на телефоне при сканировании QR и завершении передачи.',
      'Фоновый сервис Android (Foreground Service) для стабильной передачи больших файлов при сворачивании + автоочистка старого кэша шаринга.',
      'Системный трей Windows со сворачиванием при закрытии окна, ручное переименование сопряжённых устройств, автопроверка обновлений и подготовка Universal Links для iOS.',
    ],
  ),
  LuchReleaseNote(
    version: '0.1.0',
    buildNumber: 5,
    date: '30.11.2026',
    changes: [
      'Быстрая отправка в 1 касание: панель сопряжённых устройств прямо на вкладке «Отправить» с живым статусом «В сети / Офлайн» и иконками по типу устройства.',
      'Системное меню «Поделиться в Луч» на Android (файлы и текст из галереи/Telegram) и в Web PWA + кнопка «Поделиться» на принятых файлах.',
      'Быстрый буфер обмена: кнопка «Вставить и отправить» на экране отправки и автокопирование входящего текста в буфер обмена.',
      'Обновлённый интерфейс под новую иконку: графитовая палитра, иконки по типу файлов, скорость и оставшееся время (ETA), миниатюры принятых фото, поиск в истории и очистка старых карточек при новой отправке.',
      'Меню-бар macOS с фоновым приёмом при закрытии окна и системные уведомления на macOS и Android.',
    ],
  ),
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
