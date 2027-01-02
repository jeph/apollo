import Cocoa
import FlutterMacOS
import ScreenCaptureKit

/// Tells Dart what is written on a display, without Apollo's own windows.
@MainActor
final class ScreenReader: NSObject {
  /// Dart may have given up on a reading that still goes on and holds a large picture.
  private var isReading = false

  init(messenger: FlutterBinaryMessenger) {
    super.init()
    FlutterMethodChannel(name: "apollo/screen-reader", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        guard let self else { return }
        switch call.method {
        case "read": Task { result(await self.read(call.arguments as? String)) }
        default: ApolloMethodNotImplemented(result)
        }
      }
  }

  private func read(_ display: String?) async -> Any? {
    guard !isReading, let display = display.flatMap(NSScreen.named)?.displayNumber else {
      return Self.failure("failed")
    }
    isReading = true
    defer { isReading = false }
    let front: Any? = NSWorkspace.shared.frontmostApplication?.localizedName
    do {
      let filter = try await SCContentFilter.display(display)
      let settings = SCStreamConfiguration()
      settings.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
      settings.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
      settings.showsCursor = false
      let picture = try await SCScreenshotManager.captureImage(
        contentFilter: filter, configuration: settings)
      let lines = try await TextReader.read(picture, size: filter.contentRect.size)
      return ["frontApp": front ?? NSNull(), "lines": lines.map(Self.encode)]
    } catch let error as SCStreamError where error.code == .userDeclined {
      return Self.failure("notAllowed")
    } catch {
      return Self.failure("failed")
    }
  }

  private static func encode(_ line: TextReader.Line) -> [String: Any] {
    [
      "text": line.text, "left": line.area.minX, "top": line.area.minY,
      "right": line.area.maxX, "bottom": line.area.maxY,
    ]
  }

  private static func failure(_ code: String) -> FlutterError {
    FlutterError(code: code, message: nil, details: nil)
  }
}
