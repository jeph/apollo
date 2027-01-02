import Cocoa
import FlutterMacOS
import ServiceManagement

@MainActor
final class LoginItem: NSObject {
  private let channel: FlutterMethodChannel
  private let defaults: UserDefaults
  private let turnedOnKey = "apollo.login-item.on"
  // Written by Dart.
  private let assistantOnKey = "apollo.assistant.on"
  private var isOnlyOpenedByLoginItem = false

  // Only while the app finishes launching. Without the assistant, Apollo would seem not to start.
  var startsWithoutWindow: Bool {
    guard isTurnedOnHere, defaults.bool(forKey: assistantOnKey),
      let launch = NSAppleEventManager.shared().currentAppleEvent,
      launch.eventID == AEEventID(kAEOpenApplication)
    else { return false }
    return launch.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
      == OSType(keyAELaunchedAsLogInItem)
  }

  init(messenger: FlutterBinaryMessenger, defaults: UserDefaults) {
    channel = FlutterMethodChannel(name: "apollo/login-item", binaryMessenger: messenger)
    self.defaults = defaults
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    noticeChanges()
  }

  private func noticeChanges() {
    if ![.enabled, .requiresApproval].contains(SMAppService.mainApp.status) {
      defaults.removeObject(forKey: turnedOnKey)
    }
    // macOS also opens the apps again that were open before, with their windows.
    guard isTurnedOnHere != isOnlyOpenedByLoginItem else { return }
    isOnlyOpenedByLoginItem = isTurnedOnHere
    if isTurnedOnHere { NSApp.disableRelaunchOnLogin() } else { NSApp.enableRelaunchOnLogin() }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    do {
      switch call.method {
      case "state": break
      case "turnOn":
        defaults.set(true, forKey: turnedOnKey)
        try SMAppService.mainApp.register()
      case "turnOff": try SMAppService.mainApp.unregister()
      case "openSettings": SMAppService.openSystemSettingsLoginItems()
      default:
        ApolloMethodNotImplemented(result)
        return
      }
      noticeChanges()
      result(state)
    } catch {
      result(
        SMAppService.mainApp.status == .requiresApproval
          ? state
          : FlutterError(code: "login_item", message: error.localizedDescription, details: nil))
    }
  }

  // Whoever adds Apollo in System Settings still expects its window.
  private var isTurnedOnHere: Bool {
    SMAppService.mainApp.status == .enabled && defaults.bool(forKey: turnedOnKey)
  }

  private var state: String {
    switch SMAppService.mainApp.status {
    case .enabled: "on"
    case .requiresApproval: "needsApproval"
    default: "off"
    }
  }
}
