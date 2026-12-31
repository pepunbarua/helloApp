import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    let available = screen?.visibleFrame.height ?? 800
    let height = min(768, available - 64)
    contentMinSize = NSSize(width: 288, height: 512)
    contentAspectRatio = NSSize(width: 9, height: 16)
    setContentSize(NSSize(width: height * 9 / 16, height: height))
    center()
    collectionBehavior.insert(.fullScreenNone)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
