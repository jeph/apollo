import CoreGraphics

/// The mouse and keyboard events that Apollo makes. They carry a mark, which tells them apart from
/// the user's.
@MainActor
final class OwnInput {
  private static let releases: Set<CGEventType> = [.leftMouseUp, .rightMouseUp, .otherMouseUp]

  nonisolated static let mark: Int64 = 0x41_70_6F_6C_6C_6F

  /// The app under the pointer only gets the keyboard a moment after the click.
  private static let pauseAfterClick = Duration.milliseconds(300)

  let source = CGEventSource(stateID: .privateState)
  private(set) var keyCount = 0
  private(set) var lastKey = ContinuousClock.now
  private var canTypeFrom = ContinuousClock.now

  func mark(_ event: CGEvent?, flags: CGEventFlags) -> CGEvent? {
    event?.flags = flags
    event?.setIntegerValueField(.eventSourceUserData, value: Self.mark)
    return event
  }

  func post(_ event: CGEvent?, flags: CGEventFlags) throws(HandsProblem) {
    guard let event = mark(event, flags: flags) else { throw .failed }
    post(event)
  }

  /// It needs its mark already.
  func post(_ event: CGEvent) {
    event.post(tap: .cghidEventTap)
    if event.type == .keyDown {
      keyCount += 1
      lastKey = .now
    }
    if Self.releases.contains(event.type) { canTypeFrom = .now + Self.pauseAfterClick }
  }

  func waitForFocus() async throws(HandsProblem) {
    try? await Task.sleep(until: canTypeFrom)
    guard !Task.isCancelled else { throw .failed }
  }
}
