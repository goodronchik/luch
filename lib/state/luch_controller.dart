import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../core/app_version.dart';
import '../core/platform/file_io_adapter.dart';
import '../core/platform/lan_discovery.dart';
import '../core/platform/local_lan_bridge.dart';
import '../core/platform/platform_info.dart';
import '../core/protocol/transfer_models.dart';
import '../core/storage/paired_devices_store.dart';
import '../core/webrtc/pairing.dart';
import '../core/webrtc/peer_session.dart';
import '../core/webrtc/presence_client.dart';
import '../core/webrtc/signaling_client.dart';
import '../core/webrtc/transfer_protocol.dart';
import '../core/webrtc/transfer_session.dart';

enum WebRtcPhase {
  idle,
  waiting,
  connecting,
  connected,
  transferring,
  done,
  error,
}

enum SendContentMode { files, text }

class LuchController extends ChangeNotifier {
  LuchController() {
    _lanBridge = LocalLanBridge(
      onProgress: _handleProgress,
      onHistory: _handleHistory,
    );
  }

  final LuchPreferencesStore _prefsStore = LuchPreferencesStore();
  late final LocalLanBridge _lanBridge;
  final LanDiscoveryService _lanDiscovery = LanDiscoveryService();

  LuchSettings _settings = LuchSettings(
    deviceId: '',
    deviceName: PlatformInfo.defaultDeviceName(),
    serverOrigin: LuchSettings.defaultServerOrigin,
    autoAccept: true,
    theme: AppThemePreference.dark,
  );
  List<PairedDevice> _devices = [];
  String _defaultSaveDir = '';

  // Server config (STUN/TURN + signalingPath)
  List<Map<String, dynamic>> _iceServers = const [
    {
      'urls': ['stun:stun.l.google.com:19302', 'stun:stun.cloudflare.com:3478']
    }
  ];
  String _signalingPath = '/luch/signal';
  DateTime? _configFetchedAt;

  // WebRTC / Signaling / Presence state
  SignalingClient? _signaling;
  PeerSession? _peer;
  TransferSession? _transfer;
  PresenceClient? _presence;

  WebRtcPhase _phase = WebRtcPhase.idle;
  SendContentMode _sendMode = SendContentMode.files;
  bool _isHostRole = false;
  String? _activeSecret;
  String? _activePairUrl;
  int? _expiresAtMs;
  String? _peerName;
  String _signalingStatus = 'offline';
  String _presenceStatus = 'offline';
  IncomingCallEvent? _incomingCall;
  String? _lastAutoAcceptedCallId;
  String? _outgoingCallId;
  Timer? _outgoingCallTimer;
  Timer? _joinRetryTimer;
  int _joinRetryAttempts = 0;

  TransferManifest? _pendingOffer;
  String? _incomingText;
  String? _statusError;
  String? _notice;
  bool _initialized = false;
  String? _queuedDeepLink;
  IncomingSharePayload? _queuedShare;
  int _switchToReceiveTick = 0;
  int _switchToSendTick = 0;
  final Map<String, bool> _onlinePairs = {};
  String? _availableUpdateVersion;
  int? _availableUpdateBuild;
  String? _availableUpdateUrl;
  String? _updateStatusMessage;
  bool _checkingUpdates = false;
  bool _isDownloadingUpdate = false;
  double? _updateDownloadProgress;
  String? _updateDownloadStatus;

  // Queued files & transfers & history
  final List<OutgoingFileSource> _queuedFiles = [];
  String _draftText = '';
  final Map<String, TransferProgress> _transfers = {};
  final List<TransferHistoryEntry> _history = [];

  // Optional Local LAN HTTP state (native platforms only)
  List<LanAddress> _lanInterfaces = const [];
  LanAddress? _selectedLanInterface;
  List<LanPeerInfo> _lanPeers = const [];
  bool _isLanScanning = false;
  ParsedSessionUri? _connectedLanUri;
  SessionInfo? _connectedLanSession;
  bool _isLanTransferring = false;

  // Getters
  LuchSettings get settings => _settings;
  List<PairedDevice> get devices => List.unmodifiable(_devices);
  String get saveDirectoryDisplay =>
      (_settings.customSaveDirectory?.isNotEmpty ?? false)
          ? _settings.customSaveDirectory!
          : _defaultSaveDir;

  WebRtcPhase get phase => _phase;
  SendContentMode get sendMode => _sendMode;
  bool get isHostRole => _isHostRole;
  String? get activeSecret => _activeSecret;
  String? get activeManualCode =>
      _activeSecret != null ? LuchPairing.formatSecret(_activeSecret!) : null;
  String? get activePairUrl => _activePairUrl;
  int? get expiresAtMs => _expiresAtMs;
  String? get peerName => _peerName;
  String get signalingStatus => _signalingStatus;
  String get presenceStatus => _presenceStatus;
  IncomingCallEvent? get incomingCall => _incomingCall;
  int get switchToReceiveTick => _switchToReceiveTick;
  int get switchToSendTick => _switchToSendTick;
  bool isDeviceOnline(PairedDevice device) =>
      (_presenceStatus == 'online' && (_onlinePairs[device.pairId] ?? false)) ||
      matchingLanPeer(device) != null;
  int get onlineDevicesCount =>
      _devices.where((d) => isDeviceOnline(d)).length;
  List<LanPeerInfo> get lanPeers => List.unmodifiable(_lanPeers);
  bool get isLanScanning => _isLanScanning;

  LanPeerInfo? matchingLanPeer(PairedDevice device) {
    for (final peer in _lanPeers) {
      if (peer.deviceId == device.id) return peer;
    }
    return null;
  }
  String? get availableUpdateVersion => _availableUpdateVersion;
  int? get availableUpdateBuild => _availableUpdateBuild;
  String? get availableUpdateUrl => _availableUpdateUrl;
  String? get updateStatusMessage => _updateStatusMessage;
  bool get checkingUpdates => _checkingUpdates;
  bool get isDownloadingUpdate => _isDownloadingUpdate;
  double? get updateDownloadProgress => _updateDownloadProgress;
  String? get updateDownloadStatus => _updateDownloadStatus;
  TransferManifest? get pendingOffer => _pendingOffer;
  String? get incomingText => _incomingText;
  String? get statusError => _statusError;
  String? get notice => _notice;
  int get iceServersCount => _iceServers.length;

  List<OutgoingFileSource> get queuedFiles => List.unmodifiable(_queuedFiles);
  String get draftText => _draftText;
  List<TransferProgress> get transfers =>
      _transfers.values.toList().reversed.toList();
  List<TransferHistoryEntry> get history => List.unmodifiable(_history);

  // Local LAN getters
  bool get supportsLocalLan => PlatformInfo.supportsLocalLanServer;
  bool get isLanServerRunning => _lanBridge.isRunning;
  bool get isLanSending =>
      _lanBridge.isRunning && _lanBridge.mode == SessionMode.send;
  bool get isLanHostingReceive =>
      _lanBridge.isRunning && _lanBridge.mode == SessionMode.receive;
  List<LanAddress> get lanInterfaces => _lanInterfaces;
  LanAddress? get selectedLanInterface => _selectedLanInterface;
  String? get activeLanQrUrl {
    final ip = _selectedLanInterface?.ipAddress;
    if (ip == null || !_lanBridge.isRunning) return null;
    return _lanBridge.buildSessionUrl(ip);
  }

  SessionInfo? get connectedLanSession => _connectedLanSession;
  bool get isLanTransferring => _isLanTransferring;

  Future<void> initialize() async {
    final loaded = await _prefsStore.load(
      defaultDeviceName: PlatformInfo.defaultDeviceName(),
    );
    _settings = loaded.settings;
    _devices = loaded.devices;
    try {
      final savedHistory = await _prefsStore.loadHistory();
      _history
        ..clear()
        ..addAll(savedHistory);
    } catch (_) {}
    try {
      _defaultSaveDir =
          await PlatformFileStorage.resolveDefaultSaveDirectoryPath();
    } catch (_) {
      _defaultSaveDir = 'Загрузки';
    }

    _presence = PresenceClient(
      url: _buildWsUrl(),
      deviceId: _settings.deviceId,
      deviceName: _settings.deviceName,
      callbacks: PresenceCallbacks(
        onStateChange: (status) {
          _presenceStatus = status;
          if (status != 'online') {
            _onlinePairs.clear();
          }
          unawaited(
            PlatformInfo.updateTrayPresence(
              online: status == 'online',
              onlineCount: onlineDevicesCount,
            ),
          );
          notifyListeners();
        },
        onIncomingCall: _handleIncomingCall,
        onCallResult: _handleCallResult,
        onCallReply: _handleCallReply,
        onPairStatus: (pairId, online, peers) {
          _onlinePairs[pairId] = online;
          unawaited(
            PlatformInfo.updateTrayPresence(
              online: _presenceStatus == 'online',
              onlineCount: onlineDevicesCount,
            ),
          );
          notifyListeners();
        },
      ),
    );
    _syncPresenceRegistration();

    if (PlatformInfo.supportsLocalLanServer) {
      await refreshLanInterfaces();
      unawaited(
        _lanDiscovery.start(
          deviceId: _settings.deviceId,
          deviceName: _settings.deviceName,
          osKey: PlatformInfo.hostOsKey,
          customSaveDirectoryGetter: () => _settings.customSaveDirectory,
          onPeersChanged: _handleLanPeersChanged,
          onIncomingPair: _handleIncomingLanPair,
          onProgress: _handleProgress,
          onHistory: _handleHistory,
          onIncomingText: _handleIncomingLanText,
        ),
      );
    }

    PlatformInfo.listenIncomingDeepLinks(
      handleIncomingLink,
      onShare: (share) => unawaited(handleIncomingShare(share)),
    );
    _initialized = true;

    notifyListeners();
    unawaited(loadServerConfig(force: true));
    unawaited(checkForUpdates(silent: true));

    // If opened via Android App Link / Web URL `#p=<secret>` / `luch://`, switch to Receive and auto-connect.
    final initialLink =
        _queuedDeepLink ?? await PlatformInfo.consumeInitialDeepLink();
    _queuedDeepLink = null;
    if (initialLink != null && initialLink.isNotEmpty) {
      await handleIncomingLink(initialLink);
    }

    // If launched via OS "Share -> Luch" or PWA Share Target, load into Send tab.
    final initialShare =
        _queuedShare ?? await PlatformInfo.consumeInitialIncomingShare();
    _queuedShare = null;
    if (initialShare != null && !initialShare.isEmpty) {
      await handleIncomingShare(initialShare);
    }
  }

  /// Handles an incoming deep link (cold start or warm resume via QR/URL).
  Future<void> handleIncomingLink(String rawLink) async {
    final trimmed = rawLink.trim();
    if (trimmed.isEmpty) return;
    if (!_initialized) {
      _queuedDeepLink = trimmed;
      return;
    }
    _switchToReceiveTick++;
    notifyListeners();
    await connectWithInput(trimmed);
  }

  /// Handles files/text shared from OS Share Sheet or PWA share_target.
  Future<void> handleIncomingShare(IncomingSharePayload share) async {
    if (share.isEmpty) return;
    if (!_initialized) {
      _queuedShare = share;
      return;
    }
    if (_phase == WebRtcPhase.done || _phase == WebRtcPhase.error) {
      await resetWebRtcSession();
    }
    if (share.paths.isNotEmpty) {
      final sources = await PlatformFileStorage.sourcesFromFilePaths(share.paths);
      if (sources.isNotEmpty) {
        _sendMode = SendContentMode.files;
        _queuedFiles.addAll(sources);
        _notice = 'Добавлено из «Поделиться»: ${sources.length} файл.';
      }
    } else if (share.text != null && share.text!.trim().isNotEmpty) {
      _sendMode = SendContentMode.text;
      _draftText = share.text!.trim();
      _notice = 'Текст готов к отправке';
    }
    _switchToSendTick++;
    notifyListeners();
  }

  // --- Settings & Paired Devices ---

  Future<void> updateSettings({
    String? deviceName,
    String? serverOrigin,
    bool? autoAccept,
    bool? autoCopyText,
    AppThemePreference? theme,
    String? customSaveDirectory,
    bool clearCustomSaveDirectory = false,
  }) async {
    final nextName = (deviceName != null && deviceName.trim().isNotEmpty)
        ? deviceName.trim().sliceSafe(40)
        : _settings.deviceName;
    final nextOrigin = (serverOrigin != null && serverOrigin.trim().isNotEmpty)
        ? _normalizeServerOrigin(serverOrigin)
        : _settings.serverOrigin;

    final originChanged = nextOrigin != _settings.serverOrigin;

    _settings = _settings.copyWith(
      deviceName: nextName,
      serverOrigin: nextOrigin,
      autoAccept: autoAccept,
      autoCopyText: autoCopyText,
      theme: theme,
      customSaveDirectory: customSaveDirectory,
      clearCustomSaveDirectory: clearCustomSaveDirectory,
    );
    await _prefsStore.saveSettings(_settings);

    if (originChanged) {
      _configFetchedAt = null;
      await loadServerConfig(force: true);
    }
    _lanDiscovery.updateIdentity(deviceName: nextName);
    _syncPresenceRegistration();
    notifyListeners();
  }

  String _normalizeServerOrigin(String raw) {
    var clean = raw.trim();
    if (!clean.startsWith('http://') && !clean.startsWith('https://')) {
      clean = 'https://$clean';
    }
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    return clean;
  }

  Future<void> renameDevice(String id, String newName) async {
    final clean = newName.trim().sliceSafe(40);
    if (clean.isEmpty) return;
    final idx = _devices.indexWhere((d) => d.id == id);
    if (idx < 0) return;
    _devices[idx] = _devices[idx].copyWith(
      name: clean,
      nameLocked: true,
    );
    await _prefsStore.saveDevices(_devices);
    notifyListeners();
  }

  Future<void> toggleDeviceNameLock(String id) async {
    final idx = _devices.indexWhere((d) => d.id == id);
    if (idx < 0) return;
    final old = _devices[idx];
    _devices[idx] = old.copyWith(nameLocked: !old.nameLocked);
    await _prefsStore.saveDevices(_devices);
    notifyListeners();
  }

  Future<void> checkForUpdates({bool silent = false}) async {
    if (_checkingUpdates) return;
    _checkingUpdates = true;
    if (!silent) {
      _updateStatusMessage = 'Проверяем обновления...';
      notifyListeners();
    }
    try {
      Map<String, dynamic>? manifest;
      for (final suffix in ['/downloads/latest.json', '/version.json']) {
        try {
          final res = await http
              .get(Uri.parse('${_settings.serverOrigin}$suffix'))
              .timeout(const Duration(seconds: 6));
          if (res.statusCode == 200) {
            final decoded = jsonDecode(res.body);
            if (decoded is Map<String, dynamic>) {
              manifest = decoded;
              break;
            }
          }
        } catch (_) {}
      }

      if (manifest != null) {
        final remoteVer = manifest['version']?.toString() ?? '';
        final remoteBuild =
            int.tryParse(manifest['build_number']?.toString() ?? '');
        if (remoteBuild != null && remoteBuild > luchAppBuildNumber) {
          _availableUpdateVersion = remoteVer.isNotEmpty ? remoteVer : null;
          _availableUpdateBuild = remoteBuild;

          final osKey = PlatformInfo.hostOsKey;
          String? osUrl;
          final downloads = manifest['downloads'];
          if (downloads is Map<String, dynamic>) {
            final entry = downloads[osKey];
            if (entry is Map<String, dynamic>) {
              osUrl = entry['url']?.toString();
            }
          }
          _availableUpdateUrl = (osUrl != null && osUrl.isNotEmpty)
              ? osUrl
              : (luchDownloadForOsKey(osKey)?.urlForOrigin(_settings.serverOrigin) ??
                  '${_settings.serverOrigin}/download.html');

          _updateStatusMessage =
              'Доступна новая версия $remoteVer (build $remoteBuild)';
        } else {
          _availableUpdateVersion = null;
          _availableUpdateBuild = null;
          _availableUpdateUrl = null;
          if (!silent) {
            _updateStatusMessage = 'У вас актуальная версия ($luchAppVersion)';
          }
        }
      } else if (!silent) {
        _updateStatusMessage = 'Не удалось проверить обновления';
      }
    } catch (_) {
      if (!silent) {
        _updateStatusMessage = 'Нет связи с сервером обновлений';
      }
    } finally {
      _checkingUpdates = false;
      notifyListeners();
    }
  }

  Future<String?> downloadOrOpenUpdate() async {
    final osKey = PlatformInfo.hostOsKey;
    final targetUrl = _availableUpdateUrl ??
        luchDownloadForOsKey(osKey)?.urlForOrigin(_settings.serverOrigin) ??
        '${_settings.serverOrigin}/download.html';

    if (osKey == 'android' && !PlatformInfo.isWeb) {
      if (_isDownloadingUpdate) return null;
      _isDownloadingUpdate = true;
      _updateDownloadProgress = 0;
      _updateDownloadStatus = 'Подготовка загрузки...';
      notifyListeners();
      final err = await PlatformInfo.downloadAndInstallAndroidApk(
        targetUrl,
        onProgress: (frac, text) {
          _updateDownloadProgress = frac;
          _updateDownloadStatus = text;
          notifyListeners();
        },
      );
      _isDownloadingUpdate = false;
      _updateDownloadStatus = err;
      notifyListeners();
      return err;
    }

    await launchUrl(
      Uri.parse(targetUrl),
      mode: LaunchMode.externalApplication,
    );
    return null;
  }

  Future<void> forgetDevice(String id) async {
    _devices.removeWhere((d) => d.id == id);
    await _prefsStore.saveDevices(_devices);
    _syncPresenceRegistration();
    notifyListeners();
  }

  Future<void> clearAllDevices() async {
    _devices.clear();
    await _prefsStore.saveDevices(_devices);
    _syncPresenceRegistration();
    notifyListeners();
  }

  void _upsertPairedDevice({
    required String peerDeviceId,
    required String name,
    required String secret,
    String? lanIp,
    int? lanPort,
  }) {
    final normalized = LuchPairing.normalizeSecret(secret);
    final pairId = LuchPairing.pairIdFromSecret(normalized);
    final id = peerDeviceId.isNotEmpty ? peerDeviceId : 'pair:$pairId';
    PairedDevice? existing;
    for (final d in _devices) {
      if (d.id == id || d.pairId == pairId) {
        existing = d;
        break;
      }
    }
    _devices.removeWhere((d) => d.id == id || d.pairId == pairId);
    final preserveName = (existing != null && existing.nameLocked)
        ? existing.name
        : (name.isNotEmpty ? name : (existing?.name ?? 'Устройство'));
    _devices.insert(
      0,
      PairedDevice(
        id: id,
        name: preserveName,
        secret: normalized,
        pairId: pairId,
        lastSeenMs: DateTime.now().millisecondsSinceEpoch,
        nameLocked: existing?.nameLocked ?? false,
        lastLanIp: lanIp ?? existing?.lastLanIp,
        lastLanPort: (lanPort != null && lanPort > 0)
            ? lanPort
            : existing?.lastLanPort,
      ),
    );
    _prefsStore.saveDevices(_devices);
    _syncPresenceRegistration();
  }

  void _syncPresenceRegistration() {
    final pairs = _devices.map((d) => d.pairId).where((p) => p.isNotEmpty).toList();
    _presence?.updateRegistration(
      pairs: pairs,
      deviceName: _settings.deviceName,
      newUrl: _buildWsUrl(),
    );
  }

  // --- Server config (/api/config) ---

  Future<void> loadServerConfig({bool force = false}) async {
    final last = _configFetchedAt;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 10)) {
      return;
    }

    try {
      final configUri = Uri.parse('${_settings.serverOrigin}/api/config');
      final response = await http
          .get(configUri, headers: {'Cache-Control': 'no-store'})
          .timeout(const Duration(seconds: 6));
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final rawIce = decoded['iceServers'];
          if (rawIce is List && rawIce.isNotEmpty) {
            _iceServers = rawIce
                .whereType<Map>()
                .map((m) => Map<String, dynamic>.from(m))
                .toList();
          }
          final sigPath = decoded['signalingPath'];
          if (sigPath is String && sigPath.startsWith('/')) {
            _signalingPath = sigPath;
          }
          _configFetchedAt = DateTime.now();
          _syncPresenceRegistration();
          notifyListeners();
        }
      }
    } catch (_) {
      // Fallback to STUN servers if config endpoint is temporarily unreachable.
    }
  }

  String _buildWsUrl() {
    final originUri = Uri.parse(_settings.serverOrigin);
    final wsScheme = originUri.scheme == 'https' ? 'wss' : 'ws';
    final path = _signalingPath.isNotEmpty
        ? _signalingPath
        : '${originUri.path}/signal';
    return originUri.replace(scheme: wsScheme, path: path, query: null, fragment: null).toString();
  }

  // --- Draft files & text ---

  void setSendMode(SendContentMode mode) {
    _sendMode = mode;
    notifyListeners();
  }

  void setDraftText(String text) {
    _draftText = text;
    notifyListeners();
  }

  Future<void> addOutgoingSources(List<OutgoingFileSource> sources) async {
    final existingNames =
        _queuedFiles.map((e) => '${e.name}:${e.size}:${e.displayPath}').toSet();
    for (final src in sources) {
      final key = '${src.name}:${src.size}:${src.displayPath}';
      if (!existingNames.contains(key)) {
        _queuedFiles.add(src);
        existingNames.add(key);
      }
    }
    notifyListeners();
  }

  void removeQueuedFile(String id) {
    _queuedFiles.removeWhere((f) => f.id == id);
    notifyListeners();
  }

  void clearQueuedFiles() {
    _queuedFiles.clear();
    notifyListeners();
  }

  void clearStatusMessages() {
    _statusError = null;
    _notice = null;
    notifyListeners();
  }

  void clearIncomingText() {
    _incomingText = null;
    notifyListeners();
  }

  void clearCompletedTransfers() {
    _transfers.removeWhere(
      (_, v) =>
          v.status == TransferStatus.completed ||
          v.status == TransferStatus.failed,
    );
    notifyListeners();
  }

  // --- WebRTC Host & Join flows ---

  Future<void> startWebRtcSendFiles() async {
    if (_queuedFiles.isEmpty) {
      _statusError = 'Выберите хотя бы один файл для отправки.';
      notifyListeners();
      return;
    }
    _sendMode = SendContentMode.files;
    await _startHostRoom();
  }

  Future<void> startWebRtcSendText() async {
    if (_draftText.trim().isEmpty) {
      _statusError = 'Введите текст для отправки.';
      notifyListeners();
      return;
    }
    _sendMode = SendContentMode.text;
    await _startHostRoom();
  }

  Future<void> startWebRtcPairOnly() async {
    _queuedFiles.clear();
    _draftText = '';
    _sendMode = SendContentMode.files;
    await _startHostRoom();
  }

  void _clearFinishedSendProgress() {
    _transfers.removeWhere(
      (_, item) =>
          item.direction == TransferDirection.sent &&
          item.status != TransferStatus.transferring,
    );
  }

  void clearHistory() {
    _history.clear();
    unawaited(_prefsStore.saveHistory(_history));
    notifyListeners();
  }

  Future<void> addDirectoryPath(String dirPath) async {
    final sources = await PlatformFileStorage.sourcesFromDirectoryPath(dirPath);
    if (sources.isEmpty) {
      _notice = 'В выбранной папке не найдено файлов';
      notifyListeners();
      return;
    }
    await addOutgoingSources(sources);
  }

  Future<String?> pasteFromClipboard() async {
    final payload = await PlatformInfo.readClipboardPayload();
    if (payload == null || payload.isEmpty) {
      return 'Буфер обмена пуст';
    }
    if (payload.paths.isNotEmpty) {
      final sources =
          await PlatformFileStorage.sourcesFromFilePaths(payload.paths);
      if (sources.isNotEmpty) {
        _sendMode = SendContentMode.files;
        await addOutgoingSources(sources);
        return 'Добавлено из буфера: ${sources.length} файл.';
      }
    }
    if (payload.text != null && payload.text!.trim().isNotEmpty) {
      _sendMode = SendContentMode.text;
      _draftText = payload.text!.trim();
      notifyListeners();
      return 'Текст вставлен из буфера';
    }
    return 'Буфер обмена пуст';
  }

  Future<void> sendDropFilesToDevice(
    List<dynamic> dropFiles,
    PairedDevice device,
  ) async {
    final sources = await PlatformFileStorage.sourcesFromDropFiles(dropFiles);
    if (sources.isEmpty) return;
    _sendMode = SendContentMode.files;
    _queuedFiles
      ..clear()
      ..addAll(sources);
    notifyListeners();
    await connectToPairedDevice(device);
  }

  Future<void> sendDropFilesToLanPeer(
    List<dynamic> dropFiles,
    LanPeerInfo peer,
  ) async {
    final sources = await PlatformFileStorage.sourcesFromDropFiles(dropFiles);
    if (sources.isEmpty) return;
    _sendMode = SendContentMode.files;
    _queuedFiles
      ..clear()
      ..addAll(sources);
    notifyListeners();
    await pairOrSendLanPeer(peer);
  }

  Future<void> _startHostRoom() async {
    _clearFinishedSendProgress();
    await resetWebRtcSession();
    _statusError = null;
    _notice = null;

    if (_configFetchedAt == null) {
      await loadServerConfig().timeout(
        const Duration(milliseconds: 1200),
        onTimeout: () {},
      );
    } else {
      unawaited(loadServerConfig());
    }

    final secret = LuchPairing.createPairingSecret();
    final roomId = LuchPairing.roomIdFromSecret(secret);

    _isHostRole = true;
    _activeSecret = secret;
    _activePairUrl = LuchPairing.buildPairUrl(_settings.serverOrigin, secret);
    _phase = WebRtcPhase.waiting;
    _signalingStatus = 'connecting';
    notifyListeners();

    final signaling = SignalingClient(
      url: _buildWsUrl(),
      callbacks: SignalingCallbacks(
        onOpen: () {
          _signalingStatus = 'online';
          notifyListeners();
        },
        onHosted: (expiresAt) {
          _expiresAtMs = expiresAt;
          notifyListeners();
        },
        onMatched: (peerId, peerDevice, initiator) =>
            _handleMatched(peerDevice, initiator),
        onSignal: (data) => _peer?.handleSignal(data),
        onPeerLeft: _handlePeerLeft,
        onError: _handleSignalingError,
        onClose: (reason) {
          _signalingStatus = 'offline';
          if (_phase == WebRtcPhase.waiting || _phase == WebRtcPhase.connecting) {
            _phase = WebRtcPhase.error;
            _statusError = reason;
          }
          notifyListeners();
        },
      ),
    );
    _signaling = signaling;

    try {
      await signaling.connect();
      signaling.host(roomId, secret, _settings.deviceName);
    } catch (e) {
      _phase = WebRtcPhase.error;
      _statusError = 'Не удалось подключиться к серверу сигналинга: $e';
      _signalingStatus = 'offline';
      notifyListeners();
    }
  }

  /// Connects using either a WebRTC pairing QR/URL/code OR a local LAN URL.
  Future<bool> connectWithInput(String rawInput) async {
    _statusError = null;
    _notice = null;

    // 1. Try WebRTC pairing secret / URL (`#p=...`, `?p=...`, 24-char code).
    final secret = LuchPairing.parsePairInput(rawInput);
    if (secret != null) {
      await startWebRtcJoin(secret);
      return true;
    }

    // Ignore installer/download URLs accidentally routed into App Links.
    final parsedUri = Uri.tryParse(rawInput.trim());
    if (parsedUri != null &&
        (parsedUri.scheme == 'http' || parsedUri.scheme == 'https') &&
        (parsedUri.path.endsWith('.apk') ||
            parsedUri.path.contains('/downloads/') ||
            parsedUri.path.contains('/luch-dl/') ||
            parsedUri.path.endsWith('/download.html'))) {
      await launchUrl(parsedUri, mode: LaunchMode.externalApplication);
      return false;
    }

    // 2. Fallback: local Wi-Fi HTTP session URL (`http://192.168.x.x:port/s/...`).
    final lanUri = ParsedSessionUri.tryParse(rawInput);
    if (lanUri != null) {
      if (!PlatformInfo.supportsLocalLanServer) {
        _statusError =
            'Локальные HTTP-ссылки доступны в нативных приложениях. В браузере используйте QR WebRTC (#p=...).';
        notifyListeners();
        return false;
      }
      return connectToLanUri(lanUri);
    }

    _statusError =
        'Некорректный QR-код или ссылка. Ожидается QR/код «Луч» (24 символа или ссылка #p=...).';
    notifyListeners();
    return false;
  }

  Future<void> startWebRtcJoin(String secret) async {
    await resetWebRtcSession();
    _statusError = null;
    _notice = null;

    if (_configFetchedAt == null) {
      await loadServerConfig().timeout(
        const Duration(milliseconds: 1200),
        onTimeout: () {},
      );
    } else {
      unawaited(loadServerConfig());
    }
    final normalized = LuchPairing.normalizeSecret(secret);
    final roomId = LuchPairing.roomIdFromSecret(normalized);

    _isHostRole = false;
    _activeSecret = normalized;
    _activePairUrl = null;
    _phase = WebRtcPhase.connecting;
    _signalingStatus = 'connecting';
    _joinRetryAttempts = 0;
    notifyListeners();

    final signaling = SignalingClient(
      url: _buildWsUrl(),
      callbacks: SignalingCallbacks(
        onOpen: () {
          _signalingStatus = 'online';
          notifyListeners();
        },
        onMatched: (peerId, peerDevice, initiator) =>
            _handleMatched(peerDevice, initiator),
        onSignal: (data) => _peer?.handleSignal(data),
        onPeerLeft: _handlePeerLeft,
        onError: _handleSignalingError,
        onClose: (reason) {
          _signalingStatus = 'offline';
          if (_phase == WebRtcPhase.connecting) {
            _phase = WebRtcPhase.error;
            _statusError = reason;
          }
          notifyListeners();
        },
      ),
    );
    _signaling = signaling;

    try {
      await signaling.connect();
      signaling.join(roomId, normalized, _settings.deviceName);
    } catch (e) {
      _phase = WebRtcPhase.error;
      _statusError = 'Не удалось подключиться к серверу сигналинга: $e';
      _signalingStatus = 'offline';
      notifyListeners();
    }
  }

  Future<void> _handleMatched(String peerDevice, bool initiator) async {
    _joinRetryTimer?.cancel();
    _peerName = peerDevice;
    _notice = null;
    _phase = WebRtcPhase.connecting;
    notifyListeners();

    final secret = _activeSecret;
    final signaling = _signaling;
    if (secret == null || signaling == null) return;

    final peer = PeerSession(
      isHost: initiator,
      secret: secret,
      deviceName: _settings.deviceName,
      deviceId: _settings.deviceId,
      iceServers: _iceServers,
      sendSignal: (payload) => signaling.sendSignal(payload),
      onReady: (link, verifiedPeerName, peerDeviceId) =>
          _handlePeerReady(link, verifiedPeerName, peerDeviceId),
      onError: (err) {
        _phase = WebRtcPhase.error;
        _statusError = err.toString();
        notifyListeners();
      },
    );
    _peer = peer;
    try {
      await peer.initialize();
    } catch (e) {
      _phase = WebRtcPhase.error;
      _statusError = 'Ошибка инициализации WebRTC: $e';
      notifyListeners();
    }
  }

  Future<void> _handlePeerReady(
    PeerDataLink link,
    String verifiedPeerName,
    String peerDeviceId,
  ) async {
    _peerName = verifiedPeerName;
    final secret = _activeSecret;
    if (secret != null) {
      _upsertPairedDevice(
        peerDeviceId: peerDeviceId,
        name: verifiedPeerName,
        secret: secret,
      );
    }

    final session = TransferSession(
      link: link,
      peerName: verifiedPeerName,
      callbacks: TransferCallbacks(
        senderName: _settings.deviceName,
        createIncomingSink: (entry) => PlatformFileStorage.createIncomingSink(
          entry,
          customDirectoryPath: _settings.customSaveDirectory,
        ),
        onOffer: (manifest) {
          _pendingOffer = manifest;
          if (_settings.autoAccept) {
            unawaited(acceptIncomingOffer());
          } else {
            notifyListeners();
          }
        },
        onProgress: _handleProgress,
        onFinished: (results, cancelled) {
          unawaited(PlatformInfo.setForegroundTransferActive(active: false));
          if (results.isNotEmpty) {
            _appendHistoryEntries(results);
          }
          if (cancelled) {
            _phase = WebRtcPhase.connected;
            _notice = 'Передача отменена';
          } else {
            _phase = WebRtcPhase.done;
            unawaited(PlatformInfo.hapticLight());
            final receivedOk = results
                .where((r) =>
                    r.direction == TransferDirection.received && r.success)
                .toList();
            if (receivedOk.isNotEmpty) {
              final title = receivedOk.length == 1
                  ? 'Файл получен от $verifiedPeerName'
                  : 'Получено файлов: ${receivedOk.length}';
              final body = receivedOk.length == 1
                  ? receivedOk.first.fileName
                  : receivedOk.map((r) => r.fileName).take(3).join(', ');
              unawaited(PlatformInfo.showNotification(title: title, body: body));
            }
          }
          notifyListeners();
        },
        onText: (text) {
          _incomingText = text;
          _appendHistoryEntries([
            TransferHistoryEntry(
              id: 'txt_${DateTime.now().microsecondsSinceEpoch}',
              fileName: 'Текст (${text.length} симв.)',
              sizeBytes: text.length,
              direction: TransferDirection.received,
              peerName: verifiedPeerName,
              timestamp: DateTime.now(),
              success: true,
            ),
          ]);
          unawaited(PlatformInfo.hapticLight());
          if (_settings.autoCopyText) {
            unawaited(
              Clipboard.setData(ClipboardData(text: text)).catchError((_) {}),
            );
            _notice = 'Текст получен и скопирован в буфер обмена';
          }
          unawaited(
            PlatformInfo.showNotification(
              title: 'Текст от $verifiedPeerName',
              body: text.trim().replaceAll('\n', ' '),
            ),
          );
          _phase = WebRtcPhase.done;
          notifyListeners();
        },
        onPaired: (devName) {
          _notice = 'Устройство «$devName» сохранено';
          _phase = WebRtcPhase.connected;
          notifyListeners();
        },
        onError: (err) {
          unawaited(PlatformInfo.setForegroundTransferActive(active: false));
          _phase = WebRtcPhase.error;
          _statusError = err.toString();
          notifyListeners();
        },
      ),
    );
    _transfer = session;
    _phase = WebRtcPhase.connected;
    notifyListeners();

    // Auto-start queued payload if we are the host who initiated Send!
    if (_isHostRole) {
      if (_sendMode == SendContentMode.text && _draftText.trim().isNotEmpty) {
        await sendTextInActiveSession(_draftText);
      } else if (_sendMode == SendContentMode.files && _queuedFiles.isNotEmpty) {
        await sendFilesInActiveSession(List.from(_queuedFiles));
      } else {
        await session.sendPaired(_settings.deviceName);
      }
    }
  }

  Future<void> acceptIncomingOffer() async {
    final session = _transfer;
    final offer = _pendingOffer;
    if (session == null || offer == null) return;
    _pendingOffer = null;
    _phase = WebRtcPhase.transferring;
    notifyListeners();
    unawaited(
      PlatformInfo.setForegroundTransferActive(
        active: true,
        title: 'Приём файлов от ${offer.senderName}',
        body: 'Файлов: ${offer.entries.length}',
      ),
    );
    await session.acceptOffer();
  }

  Future<void> rejectIncomingOffer() async {
    final session = _transfer;
    _pendingOffer = null;
    notifyListeners();
    await session?.rejectOffer();
  }

  Future<void> sendFilesInActiveSession(List<OutgoingFileSource> files) async {
    final session = _transfer;
    if (session == null || files.isEmpty) return;
    _phase = WebRtcPhase.transferring;
    _statusError = null;
    notifyListeners();
    unawaited(
      PlatformInfo.setForegroundTransferActive(
        active: true,
        title: 'Отправка файлов',
        body: 'Файлов: ${files.length}',
      ),
    );
    try {
      await session.sendFiles(files);
    } catch (e) {
      unawaited(PlatformInfo.setForegroundTransferActive(active: false));
      _phase = WebRtcPhase.error;
      _statusError = e.toString();
      notifyListeners();
    }
  }

  Future<void> sendTextInActiveSession(String text) async {
    final session = _transfer;
    if (session == null || text.trim().isEmpty) return;
    _phase = WebRtcPhase.transferring;
    _statusError = null;
    notifyListeners();
    try {
      await session.sendText(text);
      _appendHistoryEntries([
        TransferHistoryEntry(
          id: 'txt_${DateTime.now().microsecondsSinceEpoch}',
          fileName: 'Текст (${text.trim().length} симв.)',
          sizeBytes: text.trim().length,
          direction: TransferDirection.sent,
          peerName: _peerName ?? 'Устройство',
          timestamp: DateTime.now(),
          success: true,
        ),
      ]);
      unawaited(PlatformInfo.hapticLight());
      _phase = WebRtcPhase.done;
      _notice = 'Текст доставлен';
    } catch (e) {
      _phase = WebRtcPhase.error;
      _statusError = e.toString();
    }
    notifyListeners();
  }

  Future<void> cancelActiveTransfer() async {
    await _transfer?.cancel();
  }

  void _handlePeerLeft(String reason) {
    _peer?.close();
    _peer = null;
    _transfer?.dispose(reason);
    _transfer = null;
    if (_phase == WebRtcPhase.transferring) {
      _phase = WebRtcPhase.error;
      _statusError = reason;
    } else if (_phase == WebRtcPhase.done) {
      unawaited(PlatformInfo.setForegroundTransferActive(active: false));
    _phase = WebRtcPhase.idle;
      _notice = 'Второе устройство отключилось';
      _peerName = null;
    } else {
      unawaited(PlatformInfo.setForegroundTransferActive(active: false));
    _phase = WebRtcPhase.idle;
      _notice = reason;
      _peerName = null;
    }
    notifyListeners();
  }

  void _handleSignalingError(String code, String message) {
    if (code == 'room-not-found' &&
        !_isHostRole &&
        _phase == WebRtcPhase.connecting &&
        _joinRetryAttempts < 12 &&
        _activeSecret != null) {
      _joinRetryAttempts++;
      _joinRetryTimer?.cancel();
      _joinRetryTimer = Timer(
        Duration(milliseconds: 250 + _joinRetryAttempts * 200),
        () {
          final sec = _activeSecret;
          if (sec != null && _signaling != null) {
            _signaling!.join(
              LuchPairing.roomIdFromSecret(sec),
              sec,
              _settings.deviceName,
            );
          }
        },
      );
      return;
    }

    const friendly = {
      'room-not-found':
          'Код не найден или уже использован. Попросите показать новый QR.',
      'room-full': 'К этой комнате уже подключились.',
      'room-exists': 'Комната уже существует, попробуйте ещё раз.',
      'forbidden': 'Не удалось подтвердить секрет. Отсканируйте QR заново.',
      'rate-limited': 'Слишком много попыток. Подождите минуту.',
      'server-busy': 'Сервер перегружен. Попробуйте позже.',
      'room-expired': 'Время ожидания истекло. Создайте новый QR.',
    };
    _phase = WebRtcPhase.error;
    _statusError = friendly[code] ?? message;
    _signalingStatus = 'offline';
    notifyListeners();
  }

  // --- LAN Discovery & Direct Wi-Fi Pair / Push ---

  void _handleLanPeersChanged(List<LanPeerInfo> updated) {
    _lanPeers = updated;
    var devicesChanged = false;
    for (var i = 0; i < _devices.length; i++) {
      final d = _devices[i];
      for (final p in updated) {
        if (p.deviceId == d.id && p.port > 0) {
          final nextName =
              (!d.nameLocked && p.deviceName.isNotEmpty) ? p.deviceName : d.name;
          if (d.lastLanIp != p.ipAddress ||
              d.lastLanPort != p.port ||
              nextName != d.name) {
            _devices[i] = d.copyWith(
              name: nextName,
              lastLanIp: p.ipAddress,
              lastLanPort: p.port,
            );
            devicesChanged = true;
          }
        }
      }
    }
    if (devicesChanged) {
      unawaited(_prefsStore.saveDevices(_devices));
    }
    notifyListeners();
  }

  Future<bool> _handleIncomingLanPair(
    String fromDeviceId,
    String fromName,
    String secret,
    String ipAddress,
    int port,
  ) async {
    _upsertPairedDevice(
      peerDeviceId: fromDeviceId,
      name: fromName,
      secret: secret,
      lanIp: ipAddress,
      lanPort: port,
    );
    _notice = 'Устройство «$fromName» сопряжено по Wi-Fi';
    unawaited(PlatformInfo.hapticLight());
    notifyListeners();
    return true;
  }

  void _handleIncomingLanText(String sender, String text) {
    _incomingText = text;
    _appendHistoryEntries([
      TransferHistoryEntry(
        id: 'lan_txt_${DateTime.now().microsecondsSinceEpoch}',
        fileName: 'Текст (${text.length} симв.)',
        sizeBytes: text.length,
        direction: TransferDirection.received,
        peerName: sender,
        timestamp: DateTime.now(),
        success: true,
      ),
    ]);
    unawaited(PlatformInfo.hapticLight());
    if (_settings.autoCopyText) {
      unawaited(
        Clipboard.setData(ClipboardData(text: text)).catchError((_) {}),
      );
      _notice = 'Текст от «$sender» получен по Wi-Fi и скопирован';
    } else {
      _notice = 'Получен текст от «$sender» по Wi-Fi';
    }
    unawaited(
      PlatformInfo.showNotification(
        title: 'Текст по Wi-Fi от $sender',
        body: text.trim().replaceAll('\n', ' '),
      ),
    );
    notifyListeners();
  }

  Future<void> scanLanNetwork() async {
    if (!PlatformInfo.supportsLocalLanServer) return;
    _isLanScanning = true;
    notifyListeners();
    await _lanDiscovery.scanNow();
    for (final d in _devices) {
      if (d.lastLanIp != null &&
          d.lastLanPort != null &&
          d.lastLanPort! > 0) {
        unawaited(_lanDiscovery.probeAddress(d.lastLanIp!, d.lastLanPort!));
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    _isLanScanning = false;
    notifyListeners();
  }

  Future<void> pairOrSendLanPeer(LanPeerInfo peer) async {
    _statusError = null;
    _notice = 'Подключаемся по Wi-Fi к «${peer.deviceName}»...';
    notifyListeners();

    String? existingSecret;
    for (final d in _devices) {
      if (d.id == peer.deviceId) {
        existingSecret = d.secret;
        break;
      }
    }
    final secret = existingSecret ?? LuchPairing.createPairingSecret();

    try {
      final result = await _lanDiscovery.pairWithPeer(
        ipAddress: peer.ipAddress,
        port: peer.port,
        myDeviceId: _settings.deviceId,
        myDeviceName: _settings.deviceName,
        myOsKey: PlatformInfo.hostOsKey,
        secret: secret,
      );
      final peerId = result.deviceId.isNotEmpty ? result.deviceId : peer.deviceId;
      final peerName =
          result.deviceName.isNotEmpty ? result.deviceName : peer.deviceName;
      _upsertPairedDevice(
        peerDeviceId: peerId,
        name: peerName,
        secret: secret,
        lanIp: peer.ipAddress,
        lanPort: peer.port,
      );

      final hasFiles =
          _sendMode == SendContentMode.files && _queuedFiles.isNotEmpty;
      final hasText =
          _sendMode == SendContentMode.text && _draftText.trim().isNotEmpty;

      if (hasFiles) {
        await _sendFilesOverLan(
          ip: peer.ipAddress,
          port: peer.port,
          peerLabel: peerName,
        );
      } else if (hasText) {
        await _sendTextOverLan(
          ip: peer.ipAddress,
          port: peer.port,
          peerLabel: peerName,
          text: _draftText,
        );
      } else {
        _notice = 'Устройство «$peerName» зафиксировано и сохранено';
        unawaited(PlatformInfo.hapticLight());
      }
    } catch (e) {
      _statusError = 'Не удалось подключиться по Wi-Fi к ${peer.deviceName}: $e';
    }
    notifyListeners();
  }

  Future<void> _sendFilesOverLan({
    required String ip,
    required int port,
    required String peerLabel,
  }) async {
    final files = List<OutgoingFileSource>.from(_queuedFiles);
    if (files.isEmpty) return;
    _clearFinishedSendProgress();
    _isLanTransferring = true;
    _notice = 'Отправка по Wi-Fi на «$peerLabel»...';
    notifyListeners();
    try {
      await _lanDiscovery.sendFilesToPeer(
        ipAddress: ip,
        port: port,
        peerLabel: peerLabel,
        myDeviceName: _settings.deviceName,
        files: files,
        onProgress: _handleProgress,
        onHistory: _handleHistory,
      );
      _notice = 'Отправлено по Wi-Fi на «$peerLabel»';
      unawaited(PlatformInfo.hapticLight());
    } finally {
      _isLanTransferring = false;
      notifyListeners();
    }
  }

  Future<void> _sendTextOverLan({
    required String ip,
    required int port,
    required String peerLabel,
    required String text,
  }) async {
    final clean = text.trim();
    if (clean.isEmpty) return;
    _isLanTransferring = true;
    _notice = 'Отправка текста по Wi-Fi на «$peerLabel»...';
    notifyListeners();
    try {
      await _lanDiscovery.sendTextToPeer(
        ipAddress: ip,
        port: port,
        myDeviceName: _settings.deviceName,
        text: text,
      );
      _appendHistoryEntries([
        TransferHistoryEntry(
          id: 'lan_txt_${DateTime.now().microsecondsSinceEpoch}',
          fileName: 'Текст (${clean.length} симв.)',
          sizeBytes: clean.length,
          direction: TransferDirection.sent,
          peerName: peerLabel,
          timestamp: DateTime.now(),
          success: true,
        ),
      ]);
      _notice = 'Текст доставлен по Wi-Fi на «$peerLabel»';
      unawaited(PlatformInfo.hapticLight());
    } finally {
      _isLanTransferring = false;
      notifyListeners();
    }
  }

  // --- Presence 1-tap connect to paired devices ---

  Future<void> connectToPairedDevice(PairedDevice device) async {
    final hasFiles =
        _sendMode == SendContentMode.files && _queuedFiles.isNotEmpty;
    final hasText =
        _sendMode == SendContentMode.text && _draftText.trim().isNotEmpty;

    // 1. Prefer direct local Wi-Fi when peer is reachable on LAN.
    if (PlatformInfo.supportsLocalLanServer) {
      var lanPeer = matchingLanPeer(device);
      if (lanPeer == null &&
          device.lastLanIp != null &&
          device.lastLanPort != null &&
          device.lastLanPort! > 0) {
        final reachable = await _lanDiscovery.probeAddress(
          device.lastLanIp!,
          device.lastLanPort!,
        );
        if (reachable) {
          lanPeer = matchingLanPeer(device) ??
              LanPeerInfo(
                deviceId: device.id,
                deviceName: device.name,
                osKey: 'unknown',
                ipAddress: device.lastLanIp!,
                port: device.lastLanPort!,
                lastSeenMs: DateTime.now().millisecondsSinceEpoch,
              );
        }
      }
      if (lanPeer != null && lanPeer.port > 0) {
        if (!hasFiles && !hasText) {
          await resetWebRtcSession();
          _statusError = null;
          _notice =
              '«${device.name}» в сети Wi-Fi (${lanPeer.ipAddress}) — выберите файлы и нажмите на устройство для мгновенной отправки.';
          notifyListeners();
          return;
        }
        try {
          if (hasFiles) {
            await _sendFilesOverLan(
              ip: lanPeer.ipAddress,
              port: lanPeer.port,
              peerLabel: device.name,
            );
          } else {
            await _sendTextOverLan(
              ip: lanPeer.ipAddress,
              port: lanPeer.port,
              peerLabel: device.name,
              text: _draftText,
            );
          }
          return;
        } catch (_) {
          // Fall back cleanly to WebRTC over internet if LAN push failed.
        }
      }
    }

    // 2. WebRTC + Presence signaling: host room FIRST so joiner never hits room-not-found.
    final presence = _presence;
    if (presence == null || _presenceStatus != 'online') {
      _statusError =
          'Канал присутствия не подключён. Проверьте интернет и откройте приложение на втором устройстве (или используйте поиск по Wi-Fi).';
      notifyListeners();
      return;
    }

    _clearFinishedSendProgress();
    await resetWebRtcSession();
    _statusError = null;
    _notice = 'Создаём комнату и вызываем «${device.name}»...';
    _phase = WebRtcPhase.connecting;
    _isHostRole = true;
    _activeSecret = device.secret;
    notifyListeners();

    final callId = const Uuid().v4();
    _outgoingCallId = callId;
    _outgoingCallTimer?.cancel();
    _outgoingCallTimer = Timer(const Duration(seconds: 25), () {
      if (_outgoingCallId == callId) {
        _outgoingCallId = null;
        _phase = WebRtcPhase.error;
        _statusError = 'Устройство «${device.name}» не ответило.';
        notifyListeners();
      }
    });

    await _hostWithExistingSecret(
      device.secret,
      onRoomHosted: () {
        if (_outgoingCallId != callId) return;
        presence.call(
          pairId: device.pairId,
          callId: callId,
          toDeviceId: device.id.startsWith('pair:') ? null : device.id,
        );
      },
    );
  }

  void _handleIncomingCall(IncomingCallEvent event) {
    PairedDevice? match;
    for (final d in _devices) {
      if (d.pairId == event.pairId ||
          (!d.id.startsWith('pair:') && d.id == event.fromDeviceId)) {
        match = d;
        break;
      }
    }
    if (match == null) return;

    if (_lastAutoAcceptedCallId == event.callId) return;

    // Auto-accept any paired device unless a transfer is actively running right now.
    final canAutoAccept = _phase != WebRtcPhase.transferring;
    if (canAutoAccept) {
      _lastAutoAcceptedCallId = event.callId;
      _incomingCall = null;
      _presence?.replyCall(callId: event.callId, accepted: true);
      notifyListeners();
      unawaited(startWebRtcJoin(match.secret));
      return;
    }
    _incomingCall = event;
    notifyListeners();
  }

  Future<String?> openReceivedFile(String? path) async {
    if (path == null || path.isEmpty) {
      return 'Файл недоступен для открытия';
    }
    return PlatformInfo.openFile(path);
  }

  Future<String?> openReceivedFolder(String? filePath) async {
    final target = (filePath != null && filePath.isNotEmpty)
        ? filePath
        : saveDirectoryDisplay;
    return PlatformInfo.openFileFolder(target);
  }

  Future<String?> shareReceivedFile(String? path) async {
    if (path == null || path.isEmpty) {
      return 'Файл недоступен для отправки';
    }
    final ok = await PlatformInfo.shareFile(path);
    if (ok) return null;
    return 'Поделиться файлом на этой платформе недоступно';
  }

  Future<void> acceptIncomingCall() async {
    final call = _incomingCall;
    if (call == null) return;
    _incomingCall = null;
    PairedDevice? match;
    for (final d in _devices) {
      if (d.pairId == call.pairId) {
        match = d;
        break;
      }
    }
    _presence?.replyCall(callId: call.callId, accepted: match != null);
    notifyListeners();
    if (match != null) {
      await startWebRtcJoin(match.secret);
    }
  }

  void rejectIncomingCall() {
    final call = _incomingCall;
    if (call == null) return;
    _incomingCall = null;
    _presence?.replyCall(
      callId: call.callId,
      accepted: false,
      reason: 'Отклонено пользователем',
    );
    notifyListeners();
  }

  void _handleCallResult(String callId, int delivered) {
    if (_outgoingCallId != callId) return;
    if (delivered == 0) {
      _outgoingCallTimer?.cancel();
      _outgoingCallId = null;
      _phase = WebRtcPhase.error;
      _statusError =
          'Второе устройство сейчас не в сети (откройте «Луч» на нём).';
      notifyListeners();
    }
  }

  void _handleCallReply(String callId, bool accepted, String? reason) {
    if (_outgoingCallId != callId) return;
    _outgoingCallTimer?.cancel();
    _outgoingCallId = null;
    if (!accepted) {
      unawaited(PlatformInfo.setForegroundTransferActive(active: false));
      _phase = WebRtcPhase.idle;
      _notice = reason ?? 'Вызов отклонён';
      notifyListeners();
      return;
    }
    final secret = _activeSecret;
    if (secret != null && _signaling == null) {
      unawaited(_hostWithExistingSecret(secret));
    }
  }

  Future<void> _hostWithExistingSecret(
    String secret, {
    VoidCallback? onRoomHosted,
  }) async {
    if (_configFetchedAt == null) {
      await loadServerConfig().timeout(
        const Duration(milliseconds: 1200),
        onTimeout: () {},
      );
    }
    final roomId = LuchPairing.roomIdFromSecret(secret);
    final signaling = SignalingClient(
      url: _buildWsUrl(),
      callbacks: SignalingCallbacks(
        onOpen: () {
          _signalingStatus = 'online';
          notifyListeners();
        },
        onHosted: (expiresAt) {
          _expiresAtMs = expiresAt;
          onRoomHosted?.call();
          notifyListeners();
        },
        onMatched: (peerId, peerDevice, initiator) {
          _outgoingCallTimer?.cancel();
          _outgoingCallId = null;
          _handleMatched(peerDevice, initiator);
        },
        onSignal: (data) => _peer?.handleSignal(data),
        onPeerLeft: _handlePeerLeft,
        onError: _handleSignalingError,
      ),
    );
    _signaling = signaling;
    try {
      await signaling.connect();
      signaling.host(roomId, secret, _settings.deviceName);
    } catch (e) {
      _phase = WebRtcPhase.error;
      _statusError = 'Не удалось подключиться к серверу сигналинга: $e';
      _signalingStatus = 'offline';
      notifyListeners();
    }
  }

  Future<void> resetWebRtcSession() async {
    _joinRetryTimer?.cancel();
    _outgoingCallTimer?.cancel();
    _outgoingCallId = null;
    _incomingCall = null;
    _pendingOffer = null;
    _activeSecret = null;
    _activePairUrl = null;
    _expiresAtMs = null;
    _peerName = null;
    _signalingStatus = 'offline';
    unawaited(PlatformInfo.setForegroundTransferActive(active: false));
    _phase = WebRtcPhase.idle;

    final t = _transfer;
    final p = _peer;
    final s = _signaling;
    _transfer = null;
    _peer = null;
    _signaling = null;
    t?.dispose('Сессия завершена');
    await p?.close();
    await s?.close();
    notifyListeners();
  }

  // --- Optional Local Wi-Fi Direct LAN mode (native platforms) ---

  Future<void> refreshLanInterfaces() async {
    if (!PlatformInfo.supportsLocalLanServer) return;
    _lanInterfaces = await _lanBridge.listInterfaces();
    if (_lanInterfaces.isEmpty) {
      _selectedLanInterface = null;
    } else if (_selectedLanInterface == null ||
        !_lanInterfaces.contains(_selectedLanInterface)) {
      _selectedLanInterface = _lanInterfaces.first;
    }
    notifyListeners();
  }

  void selectLanInterface(LanAddress iface) {
    _selectedLanInterface = iface;
    notifyListeners();
  }

  Future<void> startLanSend() async {
    _statusError = null;
    if (_queuedFiles.isEmpty) {
      _statusError = 'Выберите файлы для локальной раздачи.';
      notifyListeners();
      return;
    }
    await refreshLanInterfaces();
    if (_selectedLanInterface == null) {
      _statusError = 'Не найден локальный IP Wi-Fi.';
      notifyListeners();
      return;
    }
    await _lanBridge.startSendSession(_queuedFiles);
    notifyListeners();
  }

  Future<void> startLanReceiveHost() async {
    _statusError = null;
    await refreshLanInterfaces();
    if (_selectedLanInterface == null) {
      _statusError = 'Не найден локальный IP Wi-Fi.';
      notifyListeners();
      return;
    }
    await _lanBridge.startReceiveSession(
      customSaveDirectory: _settings.customSaveDirectory,
    );
    notifyListeners();
  }

  Future<void> stopLanServer() async {
    await _lanBridge.stop();
    notifyListeners();
  }

  Future<bool> connectToLanUri(ParsedSessionUri uri) async {
    try {
      final session = await _lanBridge.fetchSession(uri);
      _connectedLanUri = uri;
      _connectedLanSession = session;
      notifyListeners();
      return true;
    } catch (e) {
      _statusError = 'Не удалось подключиться к ${uri.host}:${uri.port}: $e';
      notifyListeners();
      return false;
    }
  }

  void disconnectLanPeer() {
    _connectedLanUri = null;
    _connectedLanSession = null;
    notifyListeners();
  }

  Future<void> downloadLanFiles(List<SharedFileItem> files) async {
    final uri = _connectedLanUri;
    final session = _connectedLanSession;
    if (uri == null || session == null) return;
    _isLanTransferring = true;
    notifyListeners();
    try {
      for (final file in files) {
        final savedPath = await _lanBridge.downloadFile(
          sessionUri: uri,
          file: file,
          peerName: session.deviceName,
          customSaveDirectory: _settings.customSaveDirectory,
          onProgress: _handleProgress,
        );
        _handleHistory(
          TransferHistoryEntry(
            id: 'lan_${DateTime.now().microsecondsSinceEpoch}',
            fileName: file.name,
            sizeBytes: file.sizeBytes,
            direction: TransferDirection.received,
            peerName: session.deviceName,
            timestamp: DateTime.now(),
            success: true,
            localPath: savedPath,
          ),
        );
      }
    } catch (e) {
      _statusError = e.toString();
    } finally {
      _isLanTransferring = false;
      notifyListeners();
    }
  }

  Future<void> uploadLanFiles(List<OutgoingFileSource> files) async {
    final uri = _connectedLanUri;
    final session = _connectedLanSession;
    if (uri == null || session == null) return;
    _isLanTransferring = true;
    notifyListeners();
    try {
      await _lanBridge.uploadFiles(
        sessionUri: uri,
        files: files,
        peerName: session.deviceName,
        onProgress: _handleProgress,
      );
      for (final f in files) {
        _handleHistory(
          TransferHistoryEntry(
            id: 'lan_up_${DateTime.now().microsecondsSinceEpoch}',
            fileName: f.name,
            sizeBytes: f.size,
            direction: TransferDirection.sent,
            peerName: session.deviceName,
            timestamp: DateTime.now(),
            success: true,
            localPath: f.displayPath,
          ),
        );
      }
    } catch (e) {
      _statusError = e.toString();
    } finally {
      _isLanTransferring = false;
      notifyListeners();
    }
  }

  void _handleProgress(TransferProgress progress) {
    _transfers[progress.transferId] = progress;
    notifyListeners();
  }

  void _handleHistory(TransferHistoryEntry entry) {
    _appendHistoryEntries([entry]);
    notifyListeners();
  }

  void _appendHistoryEntries(Iterable<TransferHistoryEntry> entries) {
    for (final entry in entries) {
      _history.insert(0, entry);
    }
    if (_history.length > 100) {
      _history.removeRange(100, _history.length);
    }
    unawaited(_prefsStore.saveHistory(_history));
  }

  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _presence?.dispose();
    unawaited(_lanDiscovery.stop());
    unawaited(_lanBridge.stop());
    unawaited(resetWebRtcSession());
    super.dispose();
  }
}

extension on String {
  String sliceSafe(int maxLength) =>
      length > maxLength ? substring(0, maxLength) : this;
}
