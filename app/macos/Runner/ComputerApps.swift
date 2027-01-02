import Cocoa
import FlutterMacOS

@MainActor
final class ComputerApps {
  private enum Problem: String, Error {
    case notFound, failed
  }

  private static let folders = [
    "/Applications", "/System/Applications", "/System/Library/CoreServices/Applications",
    "/System/Cryptexes/App/System/Applications", "/System/Library/CoreServices/Finder.app",
  ].map { URL(filePath: $0) }

  private static let schemes: Set = ["https", "http", "mailto", "tel", "sms", "maps"]

  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "apollo/computer-apps", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      Task {
        do throws(Problem) {
          switch (call.method, call.arguments) {
          case ("installed", _): result(await Self.installed())
          case ("open", let path as String):
            try await Self.openApp(at: path)
            result(nil)
          case ("openLink", let link as String):
            try await Self.openLink(link)
            result(nil)
          default: ApolloMethodNotImplemented(result)
          }
        } catch {
          result(FlutterError(code: error.rawValue, message: nil, details: nil))
        }
      }
    }
  }

  private static func installed() async -> [[String: Any]] {
    await InstalledApp.all(in: folders, languages: Locale.preferredLanguages).map {
      ["id": $0.path, "names": $0.names, "isApollo": $0.isApollo]
    }
  }

  private static func openApp(at path: String) async throws(Problem) {
    let url = URL(filePath: path)
    guard FileManager.default.fileExists(atPath: path) else { throw .notFound }
    guard Bundle(url: url)?.isApollo == false else { throw .failed }
    do {
      _ = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
    } catch {
      throw .failed
    }
  }

  private static func openLink(_ link: String) async throws(Problem) {
    guard let url = URL(string: link), let scheme = url.scheme, schemes.contains(scheme) else {
      throw .failed
    }
    guard NSWorkspace.shared.urlForApplication(toOpen: url) != nil else { throw .notFound }
    do {
      _ = try await NSWorkspace.shared.open(url, configuration: .init())
    } catch {
      throw .failed
    }
  }
}
