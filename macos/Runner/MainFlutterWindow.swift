import Cocoa
import FlutterMacOS
import UserNotifications

class MainFlutterWindow: NSWindow, NSWindowDelegate {
  private var deepLinkChannel: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    var windowFrame = self.frame
    windowFrame.size = NSSize(width: 1120, height: 780)
    self.title = "Луч — Обмен файлами"
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.delegate = self

    RegisterGeneratedPlugins(registry: flutterViewController)
    setupNativeChannel(flutterViewController)

    super.awakeFromNib()
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    // Keep app running in macOS menu bar to receive paired files cleanly.
    sender.orderOut(nil)
    return false
  }

  private func setupNativeChannel(_ controller: FlutterViewController) {
    let channel = FlutterMethodChannel(
      name: "app.luch.luch/deep_link",
      binaryMessenger: controller.engine.binaryMessenger
    )
    deepLinkChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "notify":
        let args = call.arguments as? [String: Any]
        let title = args?["title"] as? String ?? "Луч"
        let body = args?["body"] as? String ?? ""
        self.showNotification(title: title, body: body)
        result(true)
      case "updatePresence":
        let args = call.arguments as? [String: Any]
        let online = args?["online"] as? Bool ?? false
        let onlineCount = args?["onlineCount"] as? Int ?? 0
        let label: String
        if !online {
          label = "Готов к обмену"
        } else if onlineCount > 0 {
          label = "В сети (устройств онлайн: \(onlineCount))"
        } else {
          label = "В сети"
        }
        (NSApp.delegate as? AppDelegate)?.updateStatusText(label)
        result(true)
      case "shareFile":
        let args = call.arguments as? [String: Any]
        let path = args?["path"] as? String ?? ""
        result(self.shareFile(path: path))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func shareFile(path: String) -> Bool {
    let url = URL(fileURLWithPath: path)
    guard FileManager.default.fileExists(atPath: path), let view = self.contentView else {
      return false
    }
    let picker = NSSharingServicePicker(items: [url])
    let rect = NSRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
    picker.show(relativeTo: rect, of: view, preferredEdge: .minY)
    return true
  }

  private func showNotification(title: String, body: String) {
    // Notify only when window is hidden or app is inactive so foreground users aren't spammed.
    if NSApp.isActive && self.isVisible {
      return
    }
    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
      guard granted else { return }
      let content = UNMutableNotificationContent()
      content.title = title
      content.body = body
      content.sound = .default
      let request = UNNotificationRequest(
        identifier: UUID().uuidString,
        content: content,
        trigger: nil
      )
      center.add(request, withCompletionHandler: nil)
    }
  }
}
