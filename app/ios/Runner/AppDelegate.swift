import Flutter
import Foundation
import UIKit
import UserNotifications
import firebase_messaging

@main
@objc class AppDelegate: FlutterAppDelegate, @MainActor FlutterImplicitEngineDelegate {
  private let readNotifications = ReadNotificationHandler(
    dismiss: UNUserNotificationCenter.dismissMatchingNotifications
  )
  private var sharePayloadBridge: SharePayloadBridge?

  override init() {
    super.init()
    add(readNotifications)
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    excludeAppDataFromBackup(using: .default)
    FLTFirebaseMessagingPlugin.configureNotificationCenterDelegate()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func excludeAppDataFromBackup(using files: FileManager) {
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    for directory in [FileManager.SearchPathDirectory.documentDirectory, .libraryDirectory] {
      do {
        var url = try files.url(
          for: directory,
          in: .userDomainMask,
          appropriateFor: nil,
          create: true
        )
        try url.setResourceValues(values)
      } catch {
        NSLog("Could not exclude \(directory) from backup: \(error)")
      }
    }
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    AttachmentChannel.register(with: engineBridge.pluginRegistry)
    VoiceWaveform.register(with: engineBridge.applicationRegistrar.messenger())
    let notifications = FlutterMethodChannel(
      name: "apollo/notifications",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    notifications.setMethodCallHandler { [readNotifications] call, result in
      switch call.method {
      case "clear":
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications()
        center.removeAllPendingNotificationRequests()
        result(nil)
      case "dismissRead":
        guard let dismissal = ReplyDismissal(arguments: call.arguments) else {
          result(FlutterError(code: "invalid_arguments", message: "Invalid reads", details: nil))
          return
        }
        readNotifications.dismiss(dismissal) { _ in result(nil) }
      default:
        ApolloMethodNotImplemented(result)
      }
    }
    let channel = FlutterMethodChannel(
      name: "apollo/preview-keychain",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "accessGroup" else {
        ApolloMethodNotImplemented(result)
        return
      }
      result(Bundle.main.object(forInfoDictionaryKey: "ApolloPreviewGroup"))
    }
    sharePayloadBridge = SharePayloadBridge(
      store: .appGroup, messenger: engineBridge.applicationRegistrar.messenger())
  }

  func drainPendingShares() {
    sharePayloadBridge?.drainPending()
  }
}

@MainActor
final class ReadNotificationHandler: NSObject, @MainActor FlutterApplicationLifeCycleDelegate {
  let dismiss: ReplyDismissal.Handler

  init(dismiss: @escaping ReplyDismissal.Handler) {
    self.dismiss = dismiss
  }

  func application(
    _ application: UIApplication,
    didReceiveRemoteNotification userInfo: [AnyHashable: Any],
    fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
  ) -> Bool {
    guard let dismissal = ReplyDismissal(.read, userInfo: userInfo) else { return false }
    dismiss(dismissal) { removed in completionHandler(removed ? .newData : .noData) }
    return true
  }
}
