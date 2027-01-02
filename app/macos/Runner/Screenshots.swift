import Cocoa
import FlutterMacOS
import ScreenCaptureKit

/// Takes single pictures of a display, without Apollo's own windows.
@MainActor
final class Screenshots: NSObject {
  init(messenger: FlutterBinaryMessenger) {
    super.init()
    FlutterMethodChannel(name: "apollo/screenshots", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        switch call.method {
        case "ask":
          CGRequestScreenCaptureAccess()
          result(nil)
        case "take": Task { result(await Self.take(call.arguments as? String)) }
        default: ApolloMethodNotImplemented(result)
        }
      }
  }

  private static func take(_ display: String?) async -> Any? {
    guard let display = display.flatMap(NSScreen.named)?.displayNumber else {
      return failure("failed")
    }
    let front: Any? = NSWorkspace.shared.frontmostApplication?.localizedName
    do {
      let picture = try await SCContentFilter.display(display).picture()
      let jpeg = NSBitmapImageRep(cgImage: picture)
        .representation(using: .jpeg, properties: [.compressionFactor: 0.9])
      guard let jpeg else { return failure("failed") }
      return ["image": FlutterStandardTypedData(bytes: jpeg), "frontApp": front ?? NSNull()]
    } catch let error as SCStreamError where error.code == .userDeclined {
      return failure("denied")
    } catch {
      return failure("failed")
    }
  }

  private static func failure(_ code: String) -> FlutterError {
    FlutterError(code: code, message: nil, details: nil)
  }
}
