import 'package:flutter_test/flutter_test.dart';
import 'package:luch/core/platform/lan_discovery.dart';
import 'package:luch/core/storage/paired_devices_store.dart';
import 'package:luch/core/webrtc/pairing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('PairedDevice nameLocked and LAN address persist across saves', () async {
    final secret = LuchPairing.createPairingSecret();
    final pairId = LuchPairing.pairIdFromSecret(secret);
    SharedPreferences.setMockInitialValues({});
    final store = LuchPreferencesStore();
    await store.saveDevices([
      PairedDevice(
        id: 'dev-123',
        name: 'Рабочий ПК',
        secret: secret,
        pairId: pairId,
        lastSeenMs: 1795900000000,
        nameLocked: true,
        lastLanIp: '192.168.1.55',
        lastLanPort: 45332,
      ),
    ]);
    final loaded = await store.load(defaultDeviceName: 'Test');
    expect(loaded.devices.length, 1);
    expect(loaded.devices.first.name, 'Рабочий ПК');
    expect(loaded.devices.first.nameLocked, isTrue);
    expect(loaded.devices.first.lastLanIp, '192.168.1.55');
    expect(loaded.devices.first.lastLanPort, 45332);
  });

  test('LanDiscoveryService pairs and delivers text over loopback HTTP', () async {
    final secret = LuchPairing.createPairingSecret();
    final receiver = LanDiscoveryService();
    final sender = LanDiscoveryService();
    String? pairedFromName;
    String? receivedText;

    try {
      await receiver.start(
        deviceId: 'rx-id',
        deviceName: 'Получатель',
        osKey: 'macos',
        customSaveDirectoryGetter: () => null,
        onPeersChanged: (_) {},
        onIncomingPair: (fromId, fromName, sec, ip, port) async {
          pairedFromName = fromName;
          return true;
        },
        onProgress: (_) {},
        onHistory: (_) {},
        onIncomingText: (senderName, text) {
          receivedText = '$senderName:$text';
        },
      );
      final port = receiver.serverPort!;
      expect(port, greaterThan(0));

      final pairRes = await sender.pairWithPeer(
        ipAddress: '127.0.0.1',
        port: port,
        myDeviceId: 'tx-id',
        myDeviceName: 'Отправитель',
        myOsKey: 'android',
        secret: secret,
      );
      expect(pairRes.deviceId, 'rx-id');
      expect(pairRes.deviceName, 'Получатель');
      expect(pairedFromName, 'Отправитель');

      await sender.sendTextToPeer(
        ipAddress: '127.0.0.1',
        port: port,
        myDeviceName: 'Отправитель',
        text: 'Привет по LAN!',
      );
      expect(receivedText, 'Отправитель:Привет по LAN!');
    } finally {
      await sender.stop();
      await receiver.stop();
    }
  });
}
