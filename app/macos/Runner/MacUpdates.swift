import FlutterMacOS
import Foundation
import Sparkle

@MainActor
final class MacUpdates: NSObject, SPUUpdaterDelegate {
  private let channel: FlutterMethodChannel
  private let defaults: UserDefaults
  private let bundle: Bundle
  private lazy var controller = SPUStandardUpdaterController(
    startingUpdater: false,
    updaterDelegate: self,
    userDriverDelegate: nil
  )
  private var observations: [NSKeyValueObservation] = []
  private var scheduledBuild: String?
  private let availableKey = "apollo.sparkle.available"
  private let errorKey = "apollo.sparkle.error"

  init(messenger: FlutterBinaryMessenger, defaults: UserDefaults, bundle: Bundle) {
    channel = FlutterMethodChannel(name: "apollo/updates", binaryMessenger: messenger)
    self.defaults = defaults
    self.bundle = bundle
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let updater = controller.updater
    switch call.method {
    case "status":
      do {
        try startIfNeeded(updater)
        result(status(updater))
      } catch {
        result(FlutterError(code: "start", message: error.localizedDescription, details: nil))
      }
    case "check", "install":
      if updater.canCheckForUpdates { controller.checkForUpdates(nil) }
      result(nil)
    case "preferences":
      guard let values = call.arguments as? [String: Bool],
            let checks = values["checks"], let downloads = values["downloads"] else {
        result(FlutterError(code: "settings", message: "Invalid update settings", details: nil))
        return
      }
      updater.automaticallyChecksForUpdates = checks
      updater.automaticallyDownloadsUpdates = downloads
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func startIfNeeded(_ updater: SPUUpdater) throws {
    guard observations.isEmpty else { return }
    if defaults.object(forKey: "SUEnableAutomaticChecks") == nil,
       let saved = defaults.string(forKey: "apollo.updates"),
       let previous = try? JSONSerialization.jsonObject(with: Data(saved.utf8)) as? [String: Any],
       previous["checks"] as? Bool == false {
      updater.automaticallyChecksForUpdates = false
    }
    try updater.start()
    observations = [
      \.automaticallyChecksForUpdates,
      \.automaticallyDownloadsUpdates,
      \.sessionInProgress,
      \.canCheckForUpdates,
    ].map { (key: KeyPath<SPUUpdater, Bool>) in
      updater.observe(key) { [weak self] _, _ in
        Task { @MainActor in self?.changed() }
      }
    }
  }

  private func status(_ updater: SPUUpdater) -> [String: Any] {
    var data: [String: Any] = [
      "checks": updater.automaticallyChecksForUpdates,
      "downloads": updater.automaticallyDownloadsUpdates,
      "allowed": true,
      "checking": !updater.canCheckForUpdates,
      "phase": "idle",
    ]
    data["installed"] = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString")
    data["checked"] = updater.lastUpdateCheckDate.map { Int64($0.timeIntervalSince1970 * 1000) }
    data["error"] = defaults.string(forKey: errorKey)
    if let release = defaults.dictionary(forKey: availableKey),
       let build = release["build"] as? String,
       let current = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
       SUStandardVersionComparator.default.compareVersion(build, toVersion: current)
         == .orderedDescending {
      data["version"] = release["version"]
      data["size"] = release["size"]
      if scheduledBuild == build { data["phase"] = "ready" }
    }
    return data
  }

  private func changed() {
    channel.invokeMethod("changed", arguments: nil)
  }

  func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
    defaults.set([
      "version": item.displayVersionString,
      "build": item.versionString,
      "size": item.contentLength,
    ], forKey: availableKey)
    defaults.removeObject(forKey: errorKey)
    changed()
  }

  func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
    clearRelease()
  }

  func updater(
    _ updater: SPUUpdater,
    userDidMake choice: SPUUserUpdateChoice,
    forUpdate updateItem: SUAppcastItem,
    state: SPUUserUpdateState
  ) {
    if choice == .skip { clearRelease() }
  }

  private func clearRelease() {
    scheduledBuild = nil
    defaults.removeObject(forKey: availableKey)
    changed()
  }

  func updater(
    _ updater: SPUUpdater,
    willInstallUpdateOnQuit item: SUAppcastItem,
    immediateInstallationBlock immediateInstallHandler: @escaping () -> Void
  ) -> Bool {
    scheduledBuild = item.versionString
    changed()
    return false
  }

  func updater(
    _ updater: SPUUpdater,
    didFinishUpdateCycleFor updateCheck: SPUUpdateCheck,
    error: Error?
  ) {
    let benign = [SUError.noUpdateError, .installationCanceledError, .installationAuthorizeLaterError]
      .map { Int($0.rawValue) }
    if let error = error as NSError?,
       error.domain != SUSparkleErrorDomain || !benign.contains(error.code) {
      defaults.set(error.localizedDescription, forKey: errorKey)
    } else {
      defaults.removeObject(forKey: errorKey)
    }
    changed()
  }
}
