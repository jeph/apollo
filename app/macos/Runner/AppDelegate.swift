import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate, NSMenuItemValidation {
  @IBOutlet private weak var mainWindowItem: NSMenuItem?

  override func applicationWillFinishLaunching(_ notification: Notification) {
    super.applicationWillFinishLaunching(notification)
    guard let mainFlutterWindow else { return }
    mainWindowItem?.title = mainFlutterWindow.title
  }

  override func applicationDidFinishLaunching(_ notification: Notification) {
    (mainFlutterWindow as? MainFlutterWindow)?.start()
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationShouldTerminate(
    _ sender: NSApplication
  ) -> NSApplication.TerminateReply {
    let request = NSAppleEventManager.shared().currentAppleEvent
    let isEndingSession = request?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil
    // Flutter first cancels while it asks the Dart side, and that would call off the logout.
    return isEndingSession ? .terminateNow : super.applicationShouldTerminate(sender)
  }

  override func applicationShouldHandleReopen(
    _ sender: NSApplication,
    hasVisibleWindows: Bool
  ) -> Bool {
    guard let mainFlutterWindow, !mainFlutterWindow.isVisible else { return true }
    showMainWindow(nil)
    return false
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  @IBAction private func showMainWindow(_ sender: Any?) {
    mainFlutterWindow?.makeKeyAndOrderFront(sender)
  }

  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
    if menuItem === mainWindowItem {
      menuItem.state = mainFlutterWindow?.isMainWindow == true ? .on : .off
    }
    return true
  }
}
