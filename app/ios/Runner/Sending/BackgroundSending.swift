import Flutter
import UIKit

@MainActor
final class BackgroundSending {
  private let application: UIApplication
  private var task = UIBackgroundTaskIdentifier.invalid

  init(application: UIApplication, messenger: FlutterBinaryMessenger) {
    self.application = application
    FlutterMethodChannel(name: "apollo/sending", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        switch call.method {
        case "start":
          self?.start()
          result(nil)
        case "stop":
          self?.stop()
          result(nil)
        default:
          ApolloMethodNotImplemented(result)
        }
      }
  }

  private func start() {
    stop()
    task = application.beginBackgroundTask(withName: "Send messages") { [weak self] in
      self?.stop()
    }
  }

  private func stop() {
    guard task != .invalid else { return }
    application.endBackgroundTask(task)
    task = .invalid
  }
}
