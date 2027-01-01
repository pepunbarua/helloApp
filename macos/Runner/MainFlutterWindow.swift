import Cocoa
import ServiceManagement
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  private let status = NSMenuItem(title: "Signed out", action: nil, keyEquivalent: "")
  private var activity: NSObjectProtocol?
  private var dialChannel: FlutterMethodChannel?
  private var pendingLink: String?
  private var dialReady = false

  func openDialLink(_ url: URL) {
    guard url.scheme?.lowercased() == "tel", url.absoluteString.count <= 512 else { return }
    showPhone()
    if dialReady {
      dialChannel?.invokeMethod("dial", arguments: url.absoluteString)
    } else {
      pendingLink = url.absoluteString
    }
  }

  private var ring: NSSound?
  private var timeout: Timer?

  // Preserve the Flutter controller and its SIP connection on red close / Cmd-W.
  override func close() {
    orderOut(nil)
  }

  @objc func showPhone() {
    if isMiniaturized { deminiaturize(nil) }
    makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  private func stopRing() {
    timeout?.invalidate()
    timeout = nil
    ring?.stop()
    ring = nil
  }

  private func loginItem(_ enable: Bool? = nil) throws -> String {
    guard #available(macOS 13, *) else { return "unsupported" }
    let service = SMAppService.mainApp
    if let enable = enable {
      if enable && service.status != .enabled && service.status != .requiresApproval {
        try service.register()
      } else if !enable && service.status != .notRegistered {
        try service.unregister()
      }
    }
    switch service.status {
    case .enabled: return "enabled"
    case .requiresApproval: return "approval"
    case .notRegistered: return "disabled"
    case .notFound: return "disabled"
    @unknown default: return "unavailable"
    }
  }

  @objc private func finishLaunch() {
    let event = NSAppleEventManager.shared().currentAppleEvent
    let login = event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
      == OSType(keyAELaunchedAsLogInItem)
    let args = ProcessInfo.processInfo.arguments
    if args.contains("--enable-login") {
      do { NSLog("Login item: %@", try loginItem(true)) }
      catch { NSLog("Login item registration failed: %@", error.localizedDescription) }
    }
    if login || args.contains("--background") {
      orderOut(nil)
    } else {
      showPhone()
    }
  }

  private func installMenu(_ controller: FlutterViewController) {
    if #available(macOS 11, *) {
      item.button?.image = NSImage(systemSymbolName: "phone.fill", accessibilityDescription: "Hello Devswire")
    } else {
      item.button?.title = "☎"
    }
    item.button?.toolTip = "Hello Devswire"
    let menu = NSMenu()
    menu.addItem(status)
    menu.addItem(.separator())
    let open = menu.addItem(withTitle: "Open Hello Devswire", action: #selector(showPhone), keyEquivalent: "")
    open.target = self
    menu.addItem(withTitle: "Quit Hello Devswire", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q").target = NSApp
    item.menu = menu

    dialChannel = FlutterMethodChannel(name: "hello/dial", binaryMessenger: controller.engine.binaryMessenger)
    dialChannel?.setMethodCallHandler { [weak self] call, result in
      guard call.method == "ready" else { result(FlutterMethodNotImplemented); return }
      self?.dialReady = true
      result(self?.pendingLink)
      self?.pendingLink = nil
    }

    let channel = FlutterMethodChannel(name: "hello/mac", binaryMessenger: controller.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      switch call.method {
      case "launchAtLogin":
        do { result(try self.loginItem(call.arguments as? Bool)) }
        catch { result(FlutterError(code: "login_item", message: error.localizedDescription, details: nil)) }
        return
      case "loginSettings":
        if #available(macOS 13, *) { SMAppService.openSystemSettingsLoginItems() }
      case "status":
        if ProcessInfo.processInfo.arguments.contains("--enable-login") { NSLog("Softphone active") }
        self.status.title = call.arguments as? String ?? "Connecting…"
        if self.activity == nil {
          self.activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Receive incoming SIP calls")
        }
      case "logout":
        self.stopRing()
        if let activity = self.activity { ProcessInfo.processInfo.endActivity(activity) }
        self.activity = nil
        self.status.title = "Signed out"
      case "incoming":
        self.showPhone()
        self.stopRing()
        self.ring = NSSound(named: NSSound.Name("Glass"))
        self.ring?.loops = true
        self.ring?.play()
        self.timeout = Timer.scheduledTimer(withTimeInterval: 120, repeats: false) { [weak self] _ in
          self?.stopRing()
        }
      case "stopRing":
        self.stopRing()
      default:
        result(FlutterMethodNotImplemented)
        return
      }
      result(nil)
    }
  }

  override func awakeFromNib() {
    // No visible window is needed to start the saved session at sign-in.
    let engine = FlutterEngine(name: "Hello Devswire", project: nil, allowHeadlessExecution: true)
    engine.run(withEntrypoint: nil)
    let flutterViewController = FlutterViewController(engine: engine, nibName: nil, bundle: nil)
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
    installMenu(flutterViewController)
    NotificationCenter.default.addObserver(self, selector: #selector(finishLaunch),
      name: NSApplication.didFinishLaunchingNotification, object: nil)
  }
}
