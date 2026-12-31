import Cocoa
import FlutterMacOS
import XCTest

class RunnerTests: XCTestCase {
  @MainActor
  func testCloseKeepsFlutterSessionAndDockReopensIt() throws {
    let window = try XCTUnwrap(NSApp.windows.first { $0.contentViewController is FlutterViewController })
    let controller = try XCTUnwrap(window.contentViewController)
    let delegate = try XCTUnwrap(NSApp.delegate)
    window.performClose(nil)
    XCTAssertFalse(window.isVisible)
    XCTAssertEqual(delegate.applicationShouldTerminateAfterLastWindowClosed?(NSApp), false)
    _ = delegate.applicationShouldHandleReopen?(NSApp, hasVisibleWindows: false)
    XCTAssertTrue(window.isVisible)
    XCTAssertTrue(window.contentViewController === controller)
  }
}
