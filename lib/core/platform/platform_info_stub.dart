abstract final class PlatformInfo {
  static String platformLabel() => 'Unknown';
  static String defaultDeviceName() => 'Луч';
  static bool get isWeb => false;
  static bool get isDesktopNative => false;
  static bool get supportsLiveCamera => false;
  static bool get supportsLocalLanServer => false;
  static String? consumeInitialPairSecret() => null;
  static Future<String?> consumeInitialDeepLink() async => null;
  static void listenIncomingDeepLinks(void Function(String link) onLink) {}
  static Future<bool> openFolder(String path) async => false;
  static Future<String?> openFile(String path) async => 'Не поддерживается';
  static Future<String?> openFileFolder(String path) async =>
      'Не поддерживается';
}
