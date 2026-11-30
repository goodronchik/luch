import '../protocol/transfer_models.dart';
import 'file_io_adapter.dart';
import 'lan_discovery_stub.dart'
    if (dart.library.io) 'lan_discovery_io.dart' as impl;

/// A device discovered on the local Wi-Fi / LAN via UDP beacon or subnet probe.
class LanPeerInfo {
  const LanPeerInfo({
    required this.deviceId,
    required this.deviceName,
    required this.osKey,
    required this.ipAddress,
    required this.port,
    required this.lastSeenMs,
  });

  final String deviceId;
  final String deviceName;
  final String osKey;
  final String ipAddress;
  final int port;
  final int lastSeenMs;

  LanPeerInfo copyWith({
    String? deviceName,
    String? osKey,
    String? ipAddress,
    int? port,
    int? lastSeenMs,
  }) {
    return LanPeerInfo(
      deviceId: deviceId,
      deviceName: deviceName ?? this.deviceName,
      osKey: osKey ?? this.osKey,
      ipAddress: ipAddress ?? this.ipAddress,
      port: port ?? this.port,
      lastSeenMs: lastSeenMs ?? this.lastSeenMs,
    );
  }
}

typedef LanPeersChangedCallback = void Function(List<LanPeerInfo> peers);
typedef LanIncomingPairCallback = Future<bool> Function(
  String fromDeviceId,
  String fromName,
  String secret,
  String ipAddress,
  int port,
);
typedef LanIncomingTextCallback = void Function(
  String fromName,
  String text,
);

/// Local Wi-Fi peer discovery (UDP beacon/probe) and direct LAN pair/push HTTP inbox.
abstract class LanDiscoveryService {
  factory LanDiscoveryService() => impl.createLanDiscoveryService();

  bool get isActive;
  int? get serverPort;
  List<LanPeerInfo> get peers;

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
  });

  void updateIdentity({required String deviceName});

  Future<void> scanNow();

  Future<bool> probeAddress(String ip, int port);

  Future<({String deviceId, String deviceName})> pairWithPeer({
    required String ipAddress,
    required int port,
    required String myDeviceId,
    required String myDeviceName,
    required String myOsKey,
    required String secret,
  });

  Future<void> sendFilesToPeer({
    required String ipAddress,
    required int port,
    required String peerLabel,
    required String myDeviceName,
    required List<OutgoingFileSource> files,
    required void Function(TransferProgress progress) onProgress,
    required void Function(TransferHistoryEntry entry) onHistory,
  });

  Future<void> sendTextToPeer({
    required String ipAddress,
    required int port,
    required String myDeviceName,
    required String text,
  });

  Future<void> stop();
}
