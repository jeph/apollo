import Cocoa
import FlutterMacOS

/// Tells Dart what Pilot may use at the moment.
@MainActor
final class FreedomReporter: NSObject, @preconcurrency FlutterStreamHandler {
  private let channel: FlutterEventChannel
  private let limits: PilotLimits
  private var report: FlutterEventSink?
  private var last: PilotLimits.Freedom?

  init(messenger: FlutterBinaryMessenger, limits: PilotLimits) {
    self.limits = limits
    channel = FlutterEventChannel(name: "apollo/pilot-freedom", binaryMessenger: messenger)
    super.init()
    channel.setStreamHandler(self)
    for name in [
      NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
      NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
    ] {
      NotificationCenter.default.addObserver(
        self, selector: #selector(changed), name: name, object: nil)
    }
    for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
      DistributedNotificationCenter.default().addObserver(
        self, selector: #selector(changed), name: Notification.Name(name), object: nil,
        suspensionBehavior: .deliverImmediately)
    }
    for name in [
      NSWorkspace.sessionDidResignActiveNotification,
      NSWorkspace.sessionDidBecomeActiveNotification,
      NSWorkspace.didActivateApplicationNotification,
    ] {
      NSWorkspace.shared.notificationCenter.addObserver(
        self, selector: #selector(changed), name: name, object: nil)
    }
  }

  func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    report = events
    last = nil
    changed()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    report = nil
    return nil
  }

  // The focus is still on its way from one window to the next.
  @objc private func changed() {
    DispatchQueue.main.async {
      let freedom = self.limits.freedom
      guard freedom != self.last else { return }
      self.last = freedom
      self.report?(freedom.rawValue)
    }
  }
}
