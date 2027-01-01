import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func application(_ application: NSApplication, open urls: [URL]) {
    if let url = urls.last, let phone = mainFlutterWindow as? MainFlutterWindow {
      phone.openDialLink(url)
    }
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    guard let phone = sender.windows.compactMap({ $0 as? MainFlutterWindow }).first else {
      return true
    }
    phone.showPhone()
    return false
  }
}
