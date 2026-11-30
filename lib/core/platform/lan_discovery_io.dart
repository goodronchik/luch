import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../protocol/transfer_models.dart';
import '../webrtc/pairing.dart';
import '../webrtc/transfer_protocol.dart';
import 'file_io_adapter.dart';
import 'lan_discovery.dart';

class _IoLanDiscoveryService implements LanDiscoveryService {
  static const int discoveryPort = 45331;
  static const String multicastGroup = '239.255.77.77';
  static const Duration _peerTtl = Duration(seconds: 15);
  static const int _uploadChunkBytes = 64 * 1024;

  HttpServer? _httpServer;
  RawDatagramSocket? _udpSocket;
  Timer? _beaconTimer;
  Timer? _pruneTimer;

  String _myDeviceId = '';
  String _myDeviceName = 'Луч';
  String _myOsKey = 'unknown';
  String? Function()? _customSaveDirGetter;

  LanPeersChangedCallback? _onPeersChanged;
  LanIncomingPairCallback? _onIncomingPair;
  void Function(TransferProgress progress)? _onProgress;
  void Function(TransferHistoryEntry entry)? _onHistory;
  LanIncomingTextCallback? _onIncomingText;

  final Map<String, LanPeerInfo> _peersById = {};
  Set<String> _localIps = const {};

  @override
  bool get isActive => _httpServer != null;

  @override
  int? get serverPort => _httpServer?.port;

  @override
  List<LanPeerInfo> get peers {
    final list = _peersById.values.toList()
      ..sort((a, b) => a.deviceName.compareTo(b.deviceName));
    return List.unmodifiable(list);
  }

  @override
  Future<void> start({
    required String deviceId,
    required String deviceName,
    required String osKey,
    required String? Function() customSaveDirectoryGetter,
    required LanPeersChangedCallback onPeersChanged,
    required LanIncomingPairCallback onIncomingPair,
    required void Function(TransferProgress progress) onProgress,
    required void Function(TransferHistoryEntry entry) onHistory,
    required LanIncomingTextCallback onIncomingText,
  }) async {
    await stop();
    _myDeviceId = deviceId;
    _myDeviceName = deviceName;
    _myOsKey = osKey;
    _customSaveDirGetter = customSaveDirectoryGetter;
    _onPeersChanged = onPeersChanged;
    _onIncomingPair = onIncomingPair;
    _onProgress = onProgress;
    _onHistory = onHistory;
    _onIncomingText = onIncomingText;

    try {
      final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      _httpServer = server;
      server.listen(_handleHttpRequest, onError: (_) {}, cancelOnError: false);
    } catch (_) {
      return;
    }

    await _refreshLocalIps();
    await _bindUdpSocket();

    _sendBeaconPacket(type: 'luch-probe');
    _beaconTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _sendBeaconPacket(type: 'luch-beacon'),
    );
    _pruneTimer = Timer.periodic(
      const Duration(seconds: 4),
      (_) => _pruneStalePeers(),
    );
  }

  @override
  void updateIdentity({required String deviceName}) {
    if (deviceName.trim().isNotEmpty && deviceName != _myDeviceName) {
      _myDeviceName = deviceName;
      _sendBeaconPacket(type: 'luch-beacon');
    }
  }

  @override
  Future<void> scanNow() async {
    await _refreshLocalIps();
    _sendBeaconPacket(type: 'luch-probe');
    _sendBeaconPacket(type: 'luch-beacon');
  }

  @override
  Future<bool> probeAddress(String ip, int port) async {
    if (ip.isEmpty || port <= 0) return false;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 1);
    try {
      final req = await client
          .getUrl(Uri.parse('http://$ip:$port/luch-lan/info'))
          .timeout(const Duration(seconds: 1));
      final resp = await req.close().timeout(const Duration(seconds: 1));
      if (resp.statusCode != HttpStatus.ok) return false;
      final body = await utf8.decodeStream(resp);
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return false;
      final id = decoded['deviceId'] as String? ?? '';
      final name = decoded['deviceName'] as String? ?? 'Устройство';
      final os = decoded['osKey'] as String? ?? 'unknown';
      if (id.isNotEmpty && id != _myDeviceId) {
        _upsertDiscoveredPeer(
          LanPeerInfo(
            deviceId: id,
            deviceName: name,
            osKey: os,
            ipAddress: ip,
            port: port,
            lastSeenMs: DateTime.now().millisecondsSinceEpoch,
          ),
        );
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<({String deviceId, String deviceName})> pairWithPeer({
    required String ipAddress,
    required int port,
    required String myDeviceId,
    required String myDeviceName,
    required String myOsKey,
    required String secret,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.postUrl(
        Uri.parse('http://$ipAddress:$port/luch-lan/pair'),
      );
      req.headers.contentType = ContentType.json;
      req.write(
        jsonEncode({
          'fromDeviceId': myDeviceId,
          'fromName': myDeviceName,
          'osKey': myOsKey,
          'fromPort': serverPort ?? 0,
          'secret': secret,
        }),
      );
      final resp = await req.close().timeout(const Duration(seconds: 8));
      final body = await utf8.decodeStream(resp);
      if (resp.statusCode != HttpStatus.ok) {
        throw HttpException('Устройство отклонило сопряжение (${resp.statusCode})');
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic> || decoded['accepted'] != true) {
        throw StateError('Устройство не подтвердило сопряжение');
      }
      return (
        deviceId: decoded['deviceId'] as String? ?? '',
        deviceName: decoded['deviceName'] as String? ?? 'Устройство',
      );
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<void> sendFilesToPeer({
    required String ipAddress,
    required int port,
    required String peerLabel,
    required String myDeviceName,
    required List<OutgoingFileSource> files,
    required void Function(TransferProgress progress) onProgress,
    required void Function(TransferHistoryEntry entry) onHistory,
  }) async {
    for (final src in files) {
      final transferId =
          'lan_tx_${src.id}_${DateTime.now().microsecondsSinceEpoch}';
      final startedAt = DateTime.now();
      var sent = 0;

      onProgress(
        TransferProgress(
          transferId: transferId,
          fileName: src.name,
          bytesTransferred: 0,
          totalBytes: src.size,
          speedBytesPerSec: 0,
          status: TransferStatus.transferring,
          direction: TransferDirection.sent,
          peerLabel: peerLabel,
        ),
      );

      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 10);
      try {
        final uri = Uri(
          scheme: 'http',
          host: ipAddress,
          port: port,
          path: '/luch-lan/upload',
          queryParameters: {
            'filename': src.name,
            if (src.relativePath != null && src.relativePath!.isNotEmpty)
              'relPath': src.relativePath!,
            'sender': myDeviceName,
          },
        );
        final req = await client.postUrl(uri);
        req.headers.contentType = ContentType.binary;
        if (src.size >= 0) {
          req.contentLength = src.size;
        }

        while (sent < src.size) {
          final end = min(sent + _uploadChunkBytes, src.size);
          final chunk = await src.readRange(sent, end);
          req.add(chunk);
          sent = end;
          final elapsedSec = max(
            0.05,
            DateTime.now().difference(startedAt).inMilliseconds / 1000.0,
          );
          onProgress(
            TransferProgress(
              transferId: transferId,
              fileName: src.name,
              bytesTransferred: sent,
              totalBytes: src.size,
              speedBytesPerSec: sent / elapsedSec,
              status: TransferStatus.transferring,
              direction: TransferDirection.sent,
              peerLabel: peerLabel,
            ),
          );
        }

        final resp = await req.close();
        await resp.drain<void>();
        if (resp.statusCode != HttpStatus.ok) {
          throw HttpException('Ошибка отправки (${resp.statusCode})');
        }

        final elapsedSec = max(
          0.05,
          DateTime.now().difference(startedAt).inMilliseconds / 1000.0,
        );
        onProgress(
          TransferProgress(
            transferId: transferId,
            fileName: src.name,
            bytesTransferred: src.size,
            totalBytes: src.size,
            speedBytesPerSec: src.size / elapsedSec,
            status: TransferStatus.completed,
            direction: TransferDirection.sent,
            peerLabel: peerLabel,
          ),
        );
        onHistory(
          TransferHistoryEntry(
            id: transferId,
            fileName: src.name,
            sizeBytes: src.size,
            direction: TransferDirection.sent,
            peerName: peerLabel,
            timestamp: DateTime.now(),
            success: true,
            localPath: src.displayPath,
          ),
        );
      } catch (e) {
        onProgress(
          TransferProgress(
            transferId: transferId,
            fileName: src.name,
            bytesTransferred: sent,
            totalBytes: src.size,
            speedBytesPerSec: 0,
            status: TransferStatus.failed,
            direction: TransferDirection.sent,
            peerLabel: peerLabel,
            errorMessage: e.toString(),
          ),
        );
        rethrow;
      } finally {
        client.close(force: true);
      }
    }
  }

  @override
  Future<void> sendTextToPeer({
    required String ipAddress,
    required int port,
    required String myDeviceName,
    required String text,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.postUrl(
        Uri.parse('http://$ipAddress:$port/luch-lan/text'),
      );
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({'sender': myDeviceName, 'text': text}));
      final resp = await req.close().timeout(const Duration(seconds: 8));
      await resp.drain<void>();
      if (resp.statusCode != HttpStatus.ok) {
        throw HttpException('Ошибка доставки текста (${resp.statusCode})');
      }
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<void> stop() async {
    _beaconTimer?.cancel();
    _beaconTimer = null;
    _pruneTimer?.cancel();
    _pruneTimer = null;
    _udpSocket?.close();
    _udpSocket = null;
    final srv = _httpServer;
    _httpServer = null;
    _peersById.clear();
    if (srv != null) {
      await srv.close(force: true);
    }
  }

  Future<void> _bindUdpSocket() async {
    RawDatagramSocket? sock;
    for (final attempt in [
      () => RawDatagramSocket.bind(
            InternetAddress.anyIPv4,
            discoveryPort,
            reuseAddress: true,
            reusePort: Platform.isMacOS || Platform.isLinux,
          ),
      () => RawDatagramSocket.bind(
            InternetAddress.anyIPv4,
            discoveryPort,
            reuseAddress: true,
          ),
      () => RawDatagramSocket.bind(InternetAddress.anyIPv4, 0),
    ]) {
      try {
        sock = await attempt();
        break;
      } catch (_) {}
    }
    if (sock == null) return;
    _udpSocket = sock;
    try {
      sock.broadcastEnabled = true;
    } catch (_) {}
    try {
      sock.joinMulticast(InternetAddress(multicastGroup));
    } catch (_) {}

    sock.listen(
      (event) {
        if (event != RawSocketEvent.read) return;
        while (true) {
          final dg = sock!.receive();
          if (dg == null) break;
          _handleDatagram(dg);
        }
      },
      onError: (_) {},
      cancelOnError: false,
    );
  }

  void _handleDatagram(Datagram dg) {
    final senderIp = dg.address.address;
    if (_localIps.contains(senderIp)) return;
    try {
      final raw = utf8.decode(dg.data);
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final type = decoded['t'];
      if (type != 'luch-beacon' && type != 'luch-probe') return;

      final peerId = decoded['deviceId'] as String? ?? '';
      if (peerId.isEmpty || peerId == _myDeviceId) return;

      final port = (decoded['port'] as num?)?.toInt() ?? 0;
      if (port > 0) {
        final name = decoded['deviceName'] as String? ?? 'Устройство';
        final osKey = decoded['os'] as String? ?? 'unknown';
        _upsertDiscoveredPeer(
          LanPeerInfo(
            deviceId: peerId,
            deviceName: name.isNotEmpty ? name : 'Устройство',
            osKey: osKey,
            ipAddress: senderIp,
            port: port,
            lastSeenMs: DateTime.now().millisecondsSinceEpoch,
          ),
        );
      }

      if (type == 'luch-probe') {
        _sendBeaconPacket(type: 'luch-beacon', targetAddress: dg.address);
      }
    } catch (_) {}
  }

  void _upsertDiscoveredPeer(LanPeerInfo peer) {
    final prev = _peersById[peer.deviceId];
    final changed = prev == null ||
        prev.deviceName != peer.deviceName ||
        prev.ipAddress != peer.ipAddress ||
        prev.port != peer.port;
    _peersById[peer.deviceId] = peer;
    if (changed) {
      _onPeersChanged?.call(peers);
    }
  }

  void _pruneStalePeers() {
    final cutoff = DateTime.now().millisecondsSinceEpoch - _peerTtl.inMilliseconds;
    var removed = false;
    _peersById.removeWhere((_, peer) {
      final stale = peer.lastSeenMs < cutoff;
      if (stale) removed = true;
      return stale;
    });
    if (removed) {
      _onPeersChanged?.call(peers);
    }
  }

  Future<void> _refreshLocalIps() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
        includeLoopback: false,
      );
      final set = <String>{};
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          set.add(addr.address);
        }
      }
      _localIps = set;
    } catch (_) {}
  }

  void _sendBeaconPacket({
    required String type,
    InternetAddress? targetAddress,
  }) {
    final sock = _udpSocket;
    final port = serverPort;
    if (sock == null || port == null) return;
    final bytes = utf8.encode(
      jsonEncode({
        't': type,
        'v': 1,
        'deviceId': _myDeviceId,
        'deviceName': _myDeviceName,
        'os': _myOsKey,
        'port': port,
      }),
    );

    if (targetAddress != null) {
      try {
        sock.send(bytes, targetAddress, discoveryPort);
      } catch (_) {}
      return;
    }

    final targets = <InternetAddress>{
      InternetAddress('255.255.255.255'),
      InternetAddress(multicastGroup),
    };
    for (final ip in _localIps) {
      final parts = ip.split('.');
      if (parts.length == 4) {
        targets.add(
          InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'),
        );
      }
    }
    for (final target in targets) {
      try {
        sock.send(bytes, target, discoveryPort);
      } catch (_) {}
    }
  }

  Future<void> _handleHttpRequest(HttpRequest request) async {
    try {
      final path = request.uri.path;
      if (path == '/luch-lan/info' && request.method == 'GET') {
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'deviceId': _myDeviceId,
            'deviceName': _myDeviceName,
            'osKey': _myOsKey,
          }),
        );
        await request.response.close();
        return;
      }

      if (path == '/luch-lan/pair' && request.method == 'POST') {
        final raw = await utf8.decodeStream(request);
        final decoded = jsonDecode(raw);
        if (decoded is! Map<String, dynamic>) {
          request.response.statusCode = HttpStatus.badRequest;
          await request.response.close();
          return;
        }
        final fromDeviceId = decoded['fromDeviceId'] as String? ?? '';
        final fromName = decoded['fromName'] as String? ?? 'Устройство';
        final osKey = decoded['osKey'] as String? ?? 'unknown';
        final fromPort = (decoded['fromPort'] as num?)?.toInt() ?? 0;
        final secret = decoded['secret'] as String? ?? '';
        if (fromDeviceId.isEmpty || !LuchPairing.isValidSecret(secret)) {
          request.response.statusCode = HttpStatus.badRequest;
          await request.response.close();
          return;
        }
        final peerIp = request.connectionInfo?.remoteAddress.address ?? '';
        final accepted = await _onIncomingPair?.call(
              fromDeviceId,
              fromName,
              secret,
              peerIp,
              fromPort,
            ) ??
            false;
        if (peerIp.isNotEmpty) {
          _upsertDiscoveredPeer(
            LanPeerInfo(
              deviceId: fromDeviceId,
              deviceName: fromName,
              osKey: osKey,
              ipAddress: peerIp,
              port: fromPort,
              lastSeenMs: DateTime.now().millisecondsSinceEpoch,
            ),
          );
        }
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'accepted': accepted,
            'deviceId': _myDeviceId,
            'deviceName': _myDeviceName,
            'osKey': _myOsKey,
          }),
        );
        await request.response.close();
        return;
      }

      if (path == '/luch-lan/text' && request.method == 'POST') {
        final raw = await utf8.decodeStream(request);
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final sender = decoded['sender'] as String? ?? 'Устройство';
          final text = decoded['text'] as String? ?? '';
          if (text.isNotEmpty) {
            _onIncomingText?.call(sender, text);
          }
        }
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({'ok': true}));
        await request.response.close();
        return;
      }

      if (path == '/luch-lan/upload' && request.method == 'POST') {
        await _handleIncomingUpload(request);
        return;
      }

      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    } catch (_) {
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<void> _handleIncomingUpload(HttpRequest request) async {
    final rawName =
        request.uri.queryParameters['filename'] ?? 'received_file.bin';
    final relPathRaw = request.uri.queryParameters['relPath'];
    final sender = request.uri.queryParameters['sender'] ??
        (request.connectionInfo?.remoteAddress.address ?? 'Устройство');
    final safeName = sanitizeFileName(rawName);
    final safeRel = relPathRaw != null && relPathRaw.isNotEmpty
        ? sanitizeRelativePath(relPathRaw)
        : null;
    final total = request.contentLength > 0 ? request.contentLength : 0;
    final transferId = 'lan_rx_${DateTime.now().microsecondsSinceEpoch}';

    final entry = ManifestFileEntry(
      id: 0,
      name: safeName,
      size: total,
      type: request.headers.contentType?.mimeType ?? 'application/octet-stream',
      relativePath: safeRel,
    );
    final sink = await PlatformFileStorage.createIncomingSink(
      entry,
      customDirectoryPath: _customSaveDirGetter?.call(),
    );

    final startedAt = DateTime.now();
    var received = 0;
    _onProgress?.call(
      TransferProgress(
        transferId: transferId,
        fileName: safeName,
        bytesTransferred: 0,
        totalBytes: total,
        speedBytesPerSec: 0,
        status: TransferStatus.transferring,
        direction: TransferDirection.received,
        peerLabel: sender,
      ),
    );

    try {
      await for (final chunk in request) {
        await sink.write(chunk);
        received += chunk.length;
        final elapsedSec = max(
          0.05,
          DateTime.now().difference(startedAt).inMilliseconds / 1000.0,
        );
        _onProgress?.call(
          TransferProgress(
            transferId: transferId,
            fileName: safeName,
            bytesTransferred: received,
            totalBytes: total > 0 ? total : received,
            speedBytesPerSec: received / elapsedSec,
            status: TransferStatus.transferring,
            direction: TransferDirection.received,
            peerLabel: sender,
          ),
        );
      }
      final savedPath = await sink.close();
      final elapsedSec = max(
        0.05,
        DateTime.now().difference(startedAt).inMilliseconds / 1000.0,
      );
      _onProgress?.call(
        TransferProgress(
          transferId: transferId,
          fileName: safeName,
          bytesTransferred: received,
          totalBytes: received,
          speedBytesPerSec: received / elapsedSec,
          status: TransferStatus.completed,
          direction: TransferDirection.received,
          peerLabel: sender,
          savedPath: savedPath,
        ),
      );
      _onHistory?.call(
        TransferHistoryEntry(
          id: transferId,
          fileName: safeName,
          sizeBytes: received,
          direction: TransferDirection.received,
          peerName: sender,
          timestamp: DateTime.now(),
          success: true,
          localPath: savedPath,
        ),
      );
      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({'ok': true}));
      await request.response.close();
    } catch (e) {
      await sink.abort();
      _onProgress?.call(
        TransferProgress(
          transferId: transferId,
          fileName: safeName,
          bytesTransferred: received,
          totalBytes: total,
          speedBytesPerSec: 0,
          status: TransferStatus.failed,
          direction: TransferDirection.received,
          peerLabel: sender,
          errorMessage: e.toString(),
        ),
      );
      rethrow;
    }
  }
}

LanDiscoveryService createLanDiscoveryService() => _IoLanDiscoveryService();
