import Cocoa
import FlutterMacOS

// Flutter takes any visible window of the app for its own, such as the About panel or an update.
// Behind one of those, a closed window would count as being read.
final class MainWindowEngine: FlutterEngine {
  var lifecycle: MainWindowLifecycle?

  override func handleWillBecomeActive(_ notification: Notification) {
    MainActor.assumeIsolated { [lifecycle] in lifecycle?.appWillBecomeActive() }
  }

  override func handleWillResignActive(_ notification: Notification) {
    MainActor.assumeIsolated { [lifecycle] in lifecycle?.appWillResignActive() }
  }

  override func handleDidChangeOcclusionState(_ notification: Notification) {}
}

@MainActor
final class MainWindowLifecycle: NSObject {
  private weak var window: NSWindow?
  private var presence = WindowPresence()
  private let channel: FlutterBasicMessageChannel

  init(window: NSWindow, messenger: FlutterBinaryMessenger) {
    self.window = window
    channel = FlutterBasicMessageChannel(
      name: "flutter/lifecycle",
      binaryMessenger: messenger,
      codec: FlutterStringCodec.sharedInstance()
    )
    super.init()
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(windowDidChangeOcclusionState),
      name: NSWindow.didChangeOcclusionStateNotification,
      object: window
    )
  }

  func appWillBecomeActive() {
    presence.isAppActive = true
    // The occlusion state can be out of date here: https://github.com/flutter/flutter/issues/155977
    windowDidOpenOrClose()
  }

  func appWillResignActive() {
    presence.isAppActive = false
    publish()
  }

  func windowDidOpenOrClose() {
    presence.isWindowVisible = window?.isVisible ?? false
    publish()
  }

  @objc private func windowDidChangeOcclusionState(_ notification: Notification) {
    presence.isWindowVisible = window?.occlusionState.contains(.visible) ?? false
    publish()
  }

  private func publish() {
    channel.sendMessage(presence.state.rawValue)
  }
}
