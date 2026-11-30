import '../protocol/transfer_models.dart';
import 'file_io_adapter.dart';
import 'lan_discovery.dart';

class _StubLanDiscoveryService implements LanDiscoveryService {
  @override
  bool get isActive => false;

  @override
  int? get serverPort => null;

  @override
  List<LanPeerInfo> get peers => const [];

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
  }) async {}

  @override
  void updateIdentity({required String deviceName}) {}

  @override
  Future<void> scanNow() async {}

  @override
  Future<bool> probeAddress(String ip, int port) async => false;

  @override
  Future<({String deviceId, String deviceName})> pairWithPeer({
    required String ipAddress,
    required int port,
    required String myDeviceId,
    required String myDeviceName,
    required String myOsKey,
    required String secret,
  }) async {
    throw UnsupportedError('Поиск в локальной сети недоступен в браузере');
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
    throw UnsupportedError('Прямая отправка по LAN недоступна в браузере');
  }

  @override
  Future<void> sendTextToPeer({
    required String ipAddress,
    required int port,
    required String myDeviceName,
    required String text,
  }) async {
    throw UnsupportedError('Прямая отправка по LAN недоступна в браузере');
  }

  @override
  Future<void> stop() async {}
}

LanDiscoveryService createLanDiscoveryService() => _StubLanDiscoveryService();
