import Accelerate
import FlutterMacOS
import Synchronization
import WebRTC
import flutter_webrtc

/// Keeps what the user says out of a call while they are muted.
///
/// WebRTC turns the microphone on again whenever it starts to record, such as at the start of a
/// call or with another microphone. So all sound is blanked here, and WebRTC is muted as well,
/// because only that turns macOS's orange dot off.
final class MicrophoneMute: NSObject, ExternalAudioProcessingDelegate, Sendable {
  /// The loudest sample of a muted microphone, on the scale of 16-bit ones.
  private static let silence: Float = 1

  private let isMuted = Atomic(false)
  private let isMutingAgain = Atomic(false)
  private let queue = DispatchQueue(label: "apollo.microphone-mute")

  /// Comes before everything else that listens to the microphone.
  @MainActor
  static func register(with messenger: FlutterBinaryMessenger) {
    let mute = MicrophoneMute()
    AudioManager.sharedInstance().capturePostProcessingAdapter.addProcessing(mute)
    FlutterMethodChannel(name: "apollo/live-mute", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        guard call.method == "set", let isMuted = call.arguments as? Bool else {
          ApolloMethodNotImplemented(result)
          return
        }
        mute.isMuted.store(isMuted, ordering: .sequentiallyConsistent)
        Task {
          // Sound is blanked either way, so only turning the microphone on can fail.
          let isDone = await mute.reachDevice() || isMuted
          result(
            isDone
              ? nil : FlutterError(code: "mute", message: "Microphone unavailable", details: nil))
        }
      }
  }

  private func reachDevice() async -> Bool {
    await withCheckedContinuation { done in
      queue.async { done.resume(returning: self.passOn()) }
    }
  }

  private func passOn() -> Bool {
    guard
      let device = FlutterWebRTCPlugin.sharedSingleton()?.peerConnectionFactory?
        .audioDeviceModule
    else { return true }
    return device.setMicrophoneMuted(isMuted.load(ordering: .sequentiallyConsistent)) == 0
  }

  func audioProcessingInitialize(withSampleRate sampleRateHz: Int, channels: Int) {}

  func audioProcessingProcess(_ audioBuffer: RTCAudioBuffer) {
    guard isMuted.load(ordering: .sequentiallyConsistent) else { return }
    var loudest: Float = 0
    for channel in 0..<audioBuffer.channels {
      let samples = UnsafeMutableBufferPointer(
        start: audioBuffer.rawBuffer(forChannel: channel), count: audioBuffer.frames)
      loudest = max(loudest, vDSP.maximumMagnitude(samples))
      samples.update(repeating: 0)
    }
    if loudest > Self.silence { muteAgain() }
  }

  func audioProcessingRelease() {}

  private func muteAgain() {
    guard !isMutingAgain.exchange(true, ordering: .sequentiallyConsistent) else { return }
    queue.async {
      _ = self.passOn()
      self.isMutingAgain.store(false, ordering: .sequentiallyConsistent)
    }
  }
}
