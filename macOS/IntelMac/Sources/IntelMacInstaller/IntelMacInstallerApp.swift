#if os(macOS)
  import AppKit
  import SwiftUI

  struct IntelMacInstallerApp: App {
    @NSApplicationDelegateAdaptor(ApplicationDelegate.self) private var delegate

    var body: some Scene {
      WindowGroup("CrownOS Installer") {
        InstallationView(model: delegate.model).frame(minWidth: 620, minHeight: 460)
      }
      .commands { CommandGroup(replacing: .newItem) {} }
    }
  }

  @MainActor
  final class ApplicationDelegate: NSObject, NSApplicationDelegate {
    let model = InstallationModel()

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }

    /// A write or a resize that stops in the middle leaves unusable data.
    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
      guard model.isBusy, model.step == .drive || model.step == .space else { return .terminateNow }
      let alert = NSAlert()
      alert.messageText = "The installer is still working on a disk."
      alert.informativeText = "Wait until this step is complete, then quit."
      alert.runModal()
      return .terminateCancel
    }
  }
#endif
