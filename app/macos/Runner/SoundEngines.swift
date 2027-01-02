import AVFAudio
import Synchronization
import WebRTC
import flutter_webrtc

/// Keeps WebRTC's stopped sound engines until no device has changed for a moment.
///
/// With other headphones, WebRTC lets go of its engine at once. But macOS still tells the engine
/// about the change then, which crashes the app.
final class SoundEngines: NSObject, RTCAudioDeviceModuleDelegate, Sendable {
  private struct State {
    var stopped: [AVAudioEngine] = []
    /// Includes those that are just going.
    var kept = 0
    var isRunning = false
    var starts = 0
    /// Goes up when an engine stops and when a device changes.
    var turn = 0
  }

  private static let shared = SoundEngines()
  private static let pause: DispatchTimeInterval = .seconds(3)

  private let state = Mutex(State())

  /// Counts even an engine that failed and stopped before the next check for silence.
  static var starts: Int { shared.state.withLock { $0.starts } }

  /// Has to come before the first call.
  static func keep() {
    FlutterWebRTCPlugin.setAudioDeviceModuleObserver(shared)
    SoundDevices.listen(on: .global()) { shared.waitAgain() }
  }

  /// Many kept engines make macOS's sound code hang, so sound should only start again after this.
  static func areGone() async {
    while shared.state.withLock({ $0.kept > 0 }) { try? await Task.sleep(for: .milliseconds(100)) }
  }

  func audioDeviceModule(
    _ audioDeviceModule: RTCAudioDeviceModule, didCreateEngine engine: AVAudioEngine
  ) -> Int {
    state.withLock { state in
      state.starts += 1
      state.isRunning = true
    }
    return 0
  }

  func audioDeviceModule(
    _ audioDeviceModule: RTCAudioDeviceModule, willReleaseEngine engine: AVAudioEngine
  ) -> Int {
    waitAgain(keeping: engine)
    return 0
  }

  func audioDeviceModuleDidUpdateDevices(_ audioDeviceModule: RTCAudioDeviceModule) { waitAgain() }

  private func waitAgain(keeping engine: AVAudioEngine? = nil) {
    let turn = state.withLock { state in
      // A pending release must never see this engine with the old turn.
      if let engine {
        state.stopped.append(engine)
        state.kept += 1
        state.isRunning = false
      }
      state.turn += 1
      return state.turn
    }
    DispatchQueue.global().asyncAfter(deadline: .now() + Self.pause) { self.letGo(in: turn) }
  }

  /// Letting go of one engine interrupts another one that runs. The next stop tries again then.
  private func letGo(in turn: Int) {
    var engines = state.withLock { state in
      guard state.turn == turn, !state.isRunning else { return [AVAudioEngine]() }
      defer { state.stopped = [] }
      return state.stopped
    }
    let count = engines.count
    // Outside the lock, because that takes a while.
    engines = []
    state.withLock { $0.kept -= count }
  }

  func audioDeviceModule(
    _ audioDeviceModule: RTCAudioDeviceModule, willEnableEngine engine: AVAudioEngine,
    isPlayoutEnabled: Bool, isRecordingEnabled: Bool, isVoiceProcessingEnabled: Bool
  ) -> Int { 0 }

  func audioDeviceModule(
    _ audioDeviceModule: RTCAudioDeviceModule, willStartEngine engine: AVAudioEngine,
    isPlayoutEnabled: Bool, isRecordingEnabled: Bool
  ) -> Int { 0 }

  func audioDeviceModule(
    _ audioDeviceModule: RTCAudioDeviceModule, didStopEngine engine: AVAudioEngine,
    isPlayoutEnabled: Bool, isRecordingEnabled: Bool
  ) -> Int { 0 }

  func audioDeviceModule(
    _ audioDeviceModule: RTCAudioDeviceModule, didDisableEngine engine: AVAudioEngine,
    isPlayoutEnabled: Bool, isRecordingEnabled: Bool
  ) -> Int { 0 }

  // Both signatures are required by WebRTC.
  // swiftlint:disable:next function_parameter_count
  func audioDeviceModule(
    _ audioDeviceModule: RTCAudioDeviceModule, engine: AVAudioEngine,
    configureInputFromSource source: AVAudioNode?, toDestination destination: AVAudioNode,
    format: AVAudioFormat, context: [AnyHashable: Any]
  ) -> Int { 0 }

  // swiftlint:disable:next function_parameter_count
  func audioDeviceModule(
    _ audioDeviceModule: RTCAudioDeviceModule, engine: AVAudioEngine,
    configureOutputFromSource source: AVAudioNode, toDestination destination: AVAudioNode?,
    format: AVAudioFormat, context: [AnyHashable: Any]
  ) -> Int { 0 }

  func audioDeviceModule(
    _ audioDeviceModule: RTCAudioDeviceModule,
    didReceiveSpeechActivityEvent speechActivityEvent: RTCSpeechActivityEvent
  ) {}
}
