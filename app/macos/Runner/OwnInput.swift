import AppKit

/// The mouse and keyboard events that Apollo makes. They carry a mark, which tells them apart from
/// the user's.
@MainActor
final class OwnInput {
  nonisolated static let mark: Int64 = 0x41_70_6F_6C_6C_6F

  struct Focus {
    private(set) var canTypeFrom = ContinuousClock.now
    private var keepTarget = false

    mutating func posted(
      _ type: CGEventType, flags: CGEventFlags, at time: ContinuousClock.Instant
    ) {
      switch type {
      case .leftMouseUp, .rightMouseUp, .otherMouseUp:
        canTypeFrom = time + .milliseconds(300)
        keepTarget = false
      case .keyDown where flags.contains(.maskCommand):
        // Safari can deliver the next character before it applies a menu command like Select All.
        canTypeFrom = max(canTypeFrom, time + .milliseconds(100))
        keepTarget = true
      default: break
      }
    }

    @MainActor
    func wait(
      from now: ContinuousClock.Instant = .now, frontmost: () -> pid_t?
    ) async throws(HandsProblem) {
      guard !Task.isCancelled else { throw .failed }
      guard now < canTypeFrom else { return }
      let target = keepTarget ? frontmost() : nil
      try? await Task.sleep(until: canTypeFrom)
      guard !Task.isCancelled else { throw .failed }
      guard keepTarget else { return }
      guard let target, target == frontmost() else { throw .failed }
    }
  }

  let source = CGEventSource(stateID: .privateState)
  private(set) var keyCount = 0
  private(set) var lastKey = ContinuousClock.now
  private var focus = Focus()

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
    focus.posted(event.type, flags: event.flags, at: .now)
  }

  func waitForFocus() async throws(HandsProblem) {
    try await focus.wait { NSWorkspace.shared.frontmostApplication?.processIdentifier }
  }
}
