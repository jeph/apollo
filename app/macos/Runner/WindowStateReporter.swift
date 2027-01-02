import Cocoa
import FlutterMacOS

// Flutter only knows the state of the whole app. It counts the About panel or an update as a
// visible window too.
@MainActor
final class WindowStateReporter: NSObject {
  private let channel: FlutterMethodChannel
  private let windows = NSMapTable<NSString, NSWindow>.strongToWeakObjects()
  private var states = WindowStates()
  private var reported: [String: [String: Bool]] = [:]

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "apollo/windows", binaryMessenger: messenger)
    super.init()
    let center = NotificationCenter.default
    for (selector, name) in [
      (#selector(windowDidBecomeKey), NSWindow.didBecomeKeyNotification),
      (#selector(windowDidResignKey), NSWindow.didResignKeyNotification),
      (#selector(windowDidChangeOcclusionState), NSWindow.didChangeOcclusionStateNotification),
      (#selector(appDidBecomeActive), NSApplication.didBecomeActiveNotification),
      (#selector(appDidResignActive), NSApplication.didResignActiveNotification),
    ] {
      center.addObserver(self, selector: selector, name: name, object: nil)
    }
  }

  // The name is one of Dart's `AppWindow`.
  func follow(_ window: NSWindow, as name: String) {
    windows.setObject(window, forKey: name as NSString)
    states.visibility[name] = window.isVisible
    if window.isKeyWindow { states.keyWindow = name }
    // Flutter doesn't run yet while Apollo's own window is being made.
    if window.isVisible { publish() }
  }

  func unfollow(_ name: String) {
    windows.removeObject(forKey: name as NSString)
    states.visibility[name] = nil
    if states.keyWindow == name { states.keyWindow = nil }
    publish()
  }

  func windowDidOpenOrClose(_ window: NSWindow) {
    guard let name = name(of: window) else { return }
    states.visibility[name] = window.isVisible
    publish()
  }

  // Dart has to know before the next key arrives.
  @objc private func windowDidBecomeKey(_ notification: Notification) {
    guard let window = notification.object as? NSWindow, let name = name(of: window) else { return }
    states.keyWindow = name
    windowDidOpenOrClose(window)
  }

  @objc private func windowDidResignKey(_ notification: Notification) {
    guard let window = notification.object as? NSWindow, let name = name(of: window),
      states.keyWindow == name
    else { return }
    states.keyWindow = nil
    publish()
  }

  @objc private func windowDidChangeOcclusionState(_ notification: Notification) {
    guard let window = notification.object as? NSWindow, let name = name(of: window) else { return }
    states.visibility[name] = window.occlusionState.contains(.visible)
    publish()
  }

  @objc private func appDidBecomeActive(_ notification: Notification) {
    states.isAppActive = true
    // The occlusion state can be out of date here: https://github.com/flutter/flutter/issues/155977
    for name in states.visibility.keys {
      states.visibility[name] = windows.object(forKey: name as NSString)?.isVisible ?? false
    }
    publish()
  }

  @objc private func appDidResignActive(_ notification: Notification) {
    states.isAppActive = false
    publish()
  }

  private func name(of window: NSWindow) -> String? {
    states.visibility.keys.first { windows.object(forKey: $0 as NSString) === window }
  }

  private func publish() {
    let report = states.report
    guard report != reported else { return }
    reported = report
    channel.invokeMethod("states", arguments: report)
  }
}
