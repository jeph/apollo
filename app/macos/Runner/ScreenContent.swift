import ScreenCaptureKit

@MainActor
extension SCContentFilter {
  /// Everything on a display, and of Apollo's own windows only the given ones, which can change
  /// while macOS lists them all. Fails as
  /// `SCStreamError.userDeclined` while the user doesn't let Apollo see the screen.
  static func display(
    _ display: CGDirectDisplayID, showing windows: () -> [CGWindowID] = { [] }
  ) async throws -> SCContentFilter {
    let content = try await SCShareableContent.excludingDesktopWindows(
      false, onScreenWindowsOnly: false)
    guard let display = content.displays.first(where: { $0.displayID == display }) else {
      throw SCStreamError(.noDisplayList)
    }
    let windows = windows()
    return SCContentFilter(
      display: display,
      excludingApplications: content.applications.filter { $0.processID == getpid() },
      exceptingWindows: content.windows.filter { windows.contains($0.windowID) })
  }
}
