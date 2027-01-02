import Cocoa
import FlutterMacOS
import ScreenCaptureKit

/// Takes single pictures of a display, without Apollo's own windows.
@MainActor
final class Screenshots: NSObject {
  private static let isPictureDue = "apollo.screenshots.is-picture-due"

  private let defaults: UserDefaults

  /// Listing what is on the screen makes macOS ask the user if nobody has before.
  private var mayList = false

  /// Whether macOS has given Apollo one since it started.
  private var hasPicture = false

  /// macOS still says that Apollo may see the screen, but refused a picture.
  private var isRefused = false

  private var firstPicture: Task<Void, Never>?

  init(messenger: FlutterBinaryMessenger, defaults: UserDefaults) {
    self.defaults = defaults
    super.init()
    FlutterMethodChannel(name: "apollo/screenshots", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        switch call.method {
        case "isAllowed": Task { result(await self?.isAllowed()) }
        case "ask":
          self?.ask()
          result(nil)
        case "take": Task { result(await self?.take(call.arguments)) }
        default: ApolloMethodNotImplemented(result)
        }
      }
    // The user has to restart Apollo to let it see the screen.
    if CGPreflightScreenCaptureAccess() { takeFirstPicture() }
  }

  private func ask() {
    mayList = true
    if !hasPicture { defaults.set(true, forKey: Self.isPictureDue) }
    if CGRequestScreenCaptureAccess() { takeFirstPicture() }
  }

  /// macOS asks the user again at the first picture. That belongs to allowing it, and shouldn't
  /// interrupt an answer later.
  private func takeFirstPicture() {
    guard defaults.bool(forKey: Self.isPictureDue) else { return }
    defaults.removeObject(forKey: Self.isPictureDue)
    firstPicture = Task { _ = try? await picture(of: CGMainDisplayID(), longestEdge: 100) }
  }

  /// What macOS says about it is as old as Apollo's start, unless it lists what is on the screen.
  private func isAllowed() async -> Bool {
    if isRefused { return false }
    guard await hasAccess() else { return false }
    takeFirstPicture()
    return true
  }

  private func hasAccess() async -> Bool {
    if CGPreflightScreenCaptureAccess() { return true }
    guard mayList else { return false }
    return (try? await SCShareableContent.current) != nil
  }

  private func picture(of display: CGDirectDisplayID, longestEdge: Int) async throws -> CGImage {
    do {
      let picture = try await SCContentFilter.display(display).picture(longestEdge: longestEdge)
      hasPicture = true
      isRefused = false
      return picture
    } catch let error as SCStreamError where error.code == .userDeclined {
      hasPicture = false
      isRefused = await hasAccess()
      throw error
    }
  }

  private func take(_ arguments: Any?) async -> Any? {
    guard let arguments = arguments as? [String: Any],
      let display = (arguments["display"] as? String).flatMap(NSScreen.named)?.displayNumber,
      let longestEdge = arguments["longestEdge"] as? Int,
      let maxBytes = arguments["maxBytes"] as? Int
    else { return Self.failure("failed") }
    mayList = true
    await firstPicture?.value
    let front: Any? = NSWorkspace.shared.frontmostApplication.flatMap {
      $0 == .current ? nil : $0.localizedName
    }
    do {
      let picture = try await picture(of: display, longestEdge: longestEdge)
      if picture.isBlack { return Self.failure("blocked") }
      guard let jpeg = picture.jpeg(maxBytes: maxBytes) else { return Self.failure("failed") }
      return ["image": FlutterStandardTypedData(bytes: jpeg), "frontApp": front ?? NSNull()]
    } catch let error as SCStreamError where error.code == .userDeclined {
      return Self.failure("denied")
    } catch {
      return Self.failure("failed")
    }
  }

  private static func failure(_ code: String) -> FlutterError {
    FlutterError(code: code, message: nil, details: nil)
  }
}
