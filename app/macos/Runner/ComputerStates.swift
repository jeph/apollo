import Cocoa
import FlutterMacOS

/// Tells Flutter what decides how much may move on the screen.
@MainActor
final class ComputerStates: NSObject {
  private let channel: FlutterMethodChannel
  private var isLocked = ComputerStates.isSessionLocked
  private var isDisplayAsleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
  private var isScreenSaverOn = false
  private var isOtherUserActive = false
  private var reported: [String: Bool]?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "apollo/computer-state", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "state" else { return ApolloMethodNotImplemented(result) }
      let state = state
      reported = state
      result(state)
    }
    follow()
  }

  private func follow() {
    on(NotificationCenter.default, .NSProcessInfoPowerStateDidChange) { _ in }
    let workspace = NSWorkspace.shared.notificationCenter
    on(workspace, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification) { _ in }
    on(workspace, NSWorkspace.screensDidSleepNotification) { $0.isDisplayAsleep = true }
    on(workspace, NSWorkspace.screensDidWakeNotification) {
      $0.isDisplayAsleep = false
      $0.lookAgain()
    }
    on(workspace, NSWorkspace.sessionDidResignActiveNotification) { $0.isOtherUserActive = true }
    on(workspace, NSWorkspace.sessionDidBecomeActiveNotification) {
      $0.isOtherUserActive = false
      $0.lookAgain()
    }
    for name in ScreenNotice.allCases {
      // Otherwise an app in the background only hears of it once it comes to the front.
      DistributedNotificationCenter.default().addObserver(
        self, selector: #selector(screenDidChange), name: Notification.Name(name.rawValue),
        object: nil, suspensionBehavior: .deliverImmediately)
    }
  }

  private enum ScreenNotice: String, CaseIterable {
    case locked = "com.apple.screenIsLocked"
    case unlocked = "com.apple.screenIsUnlocked"
    case saverStarted = "com.apple.screensaver.didstart"
    case saverStopped = "com.apple.screensaver.didstop"
  }

  @objc private func screenDidChange(_ notification: Notification) {
    switch ScreenNotice(rawValue: notification.name.rawValue) {
    case .locked: isLocked = true
    case .unlocked:
      isLocked = false
      isScreenSaverOn = false
    case .saverStarted: isScreenSaverOn = true
    case .saverStopped: isScreenSaverOn = false
    case nil: break
    }
    report()
  }

  /// The user is back. Apple documents none of the notices about the screen, so one may be missing.
  private func lookAgain() {
    isLocked = Self.isSessionLocked
    isScreenSaverOn = false
  }

  private func on(
    _ center: NotificationCenter, _ name: Notification.Name,
    _ change: @escaping @MainActor (ComputerStates) -> Void
  ) {
    center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        change(self)
        self.report()
      }
    }
  }

  private func report() {
    let state = state
    guard let reported, state != reported else { return }
    self.reported = state
    channel.invokeMethod("changed", arguments: state)
  }

  private var state: [String: Bool] {
    [
      "savesPower": ProcessInfo.processInfo.isLowPowerModeEnabled,
      "reducesMotion": NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
      "isLocked": isLocked,
      "isScreenOff": isDisplayAsleep || isScreenSaverOn || isOtherUserActive,
    ]
  }

  private static var isSessionLocked: Bool {
    let session = CGSessionCopyCurrentDictionary() as? [String: Any]
    return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
  }
}
