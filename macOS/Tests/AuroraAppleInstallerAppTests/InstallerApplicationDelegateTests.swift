import AppKit
import XCTest

@testable import AuroraAppleInstallerApp

@MainActor
final class InstallerApplicationDelegateTests: XCTestCase {
  private func resetDelegateFlags() {
    InstallerApplicationDelegate.installationInProgress = false
    InstallerApplicationDelegate.removalInProgress = false
  }

  func testApplicationShouldTerminateCancelsWhileInstallationInProgress() {
    defer { resetDelegateFlags() }
    resetDelegateFlags()

    let delegate = InstallerApplicationDelegate()
    XCTAssertEqual(delegate.applicationShouldTerminate(NSApplication.shared), .terminateNow)

    InstallerApplicationDelegate.installationInProgress = true
    XCTAssertEqual(delegate.applicationShouldTerminate(NSApplication.shared), .terminateCancel)

    InstallerApplicationDelegate.installationInProgress = false
    XCTAssertEqual(delegate.applicationShouldTerminate(NSApplication.shared), .terminateNow)
  }

  func testApplicationShouldTerminateAfterLastWindowClosedIsBlockedWhileInstalling() {
    defer { resetDelegateFlags() }
    resetDelegateFlags()

    let delegate = InstallerApplicationDelegate()
    XCTAssertTrue(delegate.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared))

    InstallerApplicationDelegate.installationInProgress = true
    XCTAssertFalse(delegate.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared))

    InstallerApplicationDelegate.installationInProgress = false
    InstallerApplicationDelegate.removalInProgress = true
    XCTAssertFalse(delegate.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared))
  }

  func testWindowShouldCloseBlocksWhileInstallationOrRemovalInProgress() {
    defer { resetDelegateFlags() }
    resetDelegateFlags()

    let delegate = InstallerApplicationDelegate()
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    )
    let wrapped = RecordingWindowDelegate()
    window.delegate = wrapped
    delegate.attachCloseGuard(to: window)
    guard let closeGuard = window.delegate else {
      return XCTFail("Expected a close guard delegate on the window")
    }

    InstallerApplicationDelegate.installationInProgress = true
    XCTAssertFalse(delegate.windowShouldClose(window))
    XCTAssertFalse(closeGuard.windowShouldClose?(window) ?? true)
    XCTAssertEqual(wrapped.shouldCloseCalls, 0)

    InstallerApplicationDelegate.installationInProgress = false
    InstallerApplicationDelegate.removalInProgress = true
    XCTAssertFalse(delegate.windowShouldClose(window))
    XCTAssertFalse(closeGuard.windowShouldClose?(window) ?? true)
    XCTAssertEqual(wrapped.shouldCloseCalls, 0)

    InstallerApplicationDelegate.removalInProgress = false
    XCTAssertTrue(delegate.windowShouldClose(window))
    XCTAssertTrue(closeGuard.windowShouldClose?(window) ?? false)
    XCTAssertEqual(wrapped.shouldCloseCalls, 1)

    wrapped.allowClose = false
    XCTAssertFalse(closeGuard.windowShouldClose?(window) ?? true)
    XCTAssertEqual(wrapped.shouldCloseCalls, 2)
  }
}

@MainActor
private final class RecordingWindowDelegate: NSObject, NSWindowDelegate {
  var allowClose = true
  private(set) var shouldCloseCalls = 0

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    shouldCloseCalls += 1
    return allowClose
  }
}
