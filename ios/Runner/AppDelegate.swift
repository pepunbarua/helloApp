import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var dialChannel: FlutterMethodChannel?
  private var pendingLink: String?
  private var dialReady = false

  override func application(_ app: UIApplication, open url: URL,
      options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
    guard url.scheme?.lowercased() == "tel", url.absoluteString.count <= 512 else {
      return super.application(app, open: url, options: options)
    }
    if dialReady {
      dialChannel?.invokeMethod("dial", arguments: url.absoluteString)
    } else {
      pendingLink = url.absoluteString
    }
    return true
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // A device build without a main storyboard needs its own Flutter window.
    if window == nil {
      let root = FlutterViewController(project: nil, nibName: nil, bundle: nil)
      window = UIWindow(frame: UIScreen.main.bounds)
      window?.rootViewController = root
      window?.makeKeyAndVisible()
    }
    if let controller = window?.rootViewController as? FlutterViewController {
      dialChannel = FlutterMethodChannel(name: "hello/dial", binaryMessenger: controller.binaryMessenger)
      dialChannel?.setMethodCallHandler { [weak self] call, result in
        guard call.method == "ready" else { result(FlutterMethodNotImplemented); return }
        self?.dialReady = true
        result(self?.pendingLink)
        self?.pendingLink = nil
      }
    }
    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
