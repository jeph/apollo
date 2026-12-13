import Flutter
import Foundation
import Security
import UIKit
import UserNotifications
import firebase_messaging

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let readNotifications = ReadNotificationHandler(
    dismiss: UNUserNotificationCenter.current().dismissReplies
  )

  override init() {
    super.init()
    add(readNotifications)
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    excludeAppDataFromBackup(using: .default)
    if application.isProtectedDataAvailable {
      Self.makeCredentialsDeviceOnly()
    } else {
      NotificationCenter.default.addObserver(
        self,
        selector: #selector(protectedDataAvailable(_:)),
        name: UIApplication.protectedDataDidBecomeAvailableNotification,
        object: application
      )
    }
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

  @objc private func protectedDataAvailable(_ notification: Notification) {
    NotificationCenter.default.removeObserver(
      self,
      name: notification.name,
      object: notification.object
    )
    Self.makeCredentialsDeviceOnly()
  }

  static func makeCredentialsDeviceOnly(service: String = "flutter_secure_storage_service") {
    let query: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: service,
      kSecAttrAccessible: kSecAttrAccessibleWhenUnlocked,
    ]
    let attributes = [kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
    let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    if status != errSecSuccess && status != errSecItemNotFound {
      NSLog("Could not restrict existing credentials to this device: \(status)")
    }
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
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
        result(FlutterMethodNotImplemented)
      }
    }
    let channel = FlutterMethodChannel(
      name: "apollo/preview-keychain",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "accessGroup" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(Bundle.main.object(forInfoDictionaryKey: "ApolloPreviewGroup"))
    }
  }
}

final class ReadNotificationHandler: NSObject, FlutterApplicationLifeCycleDelegate {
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
