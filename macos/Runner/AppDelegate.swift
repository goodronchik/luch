import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var statusItem: NSStatusItem?
  private var statusLineItem: NSMenuItem?

  override func applicationDidFinishLaunching(_ notification: Notification) {
    setupStatusBar()
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if !flag {
      showMainWindow()
    }
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  private func setupStatusBar() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    if let button = item.button {
      if let icon = NSImage(named: NSImage.Name("AppIcon"))?.copy() as? NSImage {
        icon.size = NSSize(width: 18, height: 18)
        icon.isTemplate = false
        button.image = icon
      } else {
        button.title = "Луч"
      }
      button.toolTip = "Луч — обмен файлами"
    }

    let menu = NSMenu()
    let openItem = NSMenuItem(title: "Открыть «Луч»", action: #selector(onOpenWindow), keyEquivalent: "")
    openItem.target = self
    menu.addItem(openItem)

    let stateItem = NSMenuItem(title: "Статус: Готов к обмену", action: nil, keyEquivalent: "")
    stateItem.isEnabled = false
    menu.addItem(stateItem)
    statusLineItem = stateItem

    menu.addItem(NSMenuItem.separator())

    let quitItem = NSMenuItem(title: "Выйти из «Луч»", action: #selector(onQuitApp), keyEquivalent: "q")
    quitItem.target = self
    menu.addItem(quitItem)

    item.menu = menu
    statusItem = item
  }

  func updateStatusText(_ text: String) {
    statusLineItem?.title = "Статус: \(text)"
  }

  @objc private func onOpenWindow() {
    showMainWindow()
  }

  @objc private func onQuitApp() {
    NSApp.terminate(nil)
  }

  private func showMainWindow() {
    NSApp.activate(ignoringOtherApps: true)
    if let window = NSApp.windows.first(where: { $0 is MainFlutterWindow }) ?? NSApp.windows.first {
      window.makeKeyAndOrderFront(nil)
    }
  }
}
