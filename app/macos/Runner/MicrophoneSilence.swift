import Synchronization

/// Both tracks go quiet together without changing the user's mute choice or stopping the engine.
final class SoundGate: Sendable {
  private let closed = Atomic(false)

  var isClosed: Bool {
    get { closed.load(ordering: .relaxed) }
    set { closed.store(newValue, ordering: .relaxed) }
  }

  func pass(_ samples: UnsafeMutableBufferPointer<Float>) {
    if isClosed { samples.update(repeating: 0) }
  }
}

/// Count missing chunks, not quiet samples. Pilot can wait for permission to share the screen
/// before it opens the microphone.
struct MicrophoneSilence {
  private static let longestSilence = 10
  private static let longestChange = 30
  private var hasStarted = false
  private var silentSeconds = 0

  mutating func devicesReturned() {
    // A restart is allowed some silence, but still owes us sound.
    silentSeconds = 0
  }

  mutating func isLost(heard: Bool, hasEngine: Bool, isChanging: Bool) -> Bool {
    if heard {
      hasStarted = true
      silentSeconds = 0
      return false
    }
    if hasEngine { hasStarted = true }
    guard hasStarted || isChanging else { return false }
    silentSeconds += 1
    return silentSeconds == (isChanging ? Self.longestChange : Self.longestSilence)
  }
}
