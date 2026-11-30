import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var deepLinkChannel: FlutterMethodChannel?
  private var pendingLink: String?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let url = launchOptions?[.url] as? URL {
      pendingLink = url.absoluteString
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "app.luch.luch/deep_link",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    deepLinkChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "getInitialLink":
        let link = self?.pendingLink
        self?.pendingLink = nil
        result(link)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func handleIncomingUrl(_ url: URL) {
    let raw = url.absoluteString
    if let channel = deepLinkChannel {
      channel.invokeMethod("onLink", arguments: raw)
    } else {
      pendingLink = raw
    }
  }
}
