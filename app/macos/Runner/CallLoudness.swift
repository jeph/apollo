import FlutterMacOS
import WebRTC
import flutter_webrtc

/// Tells Dart how loud one side of a call is.
@MainActor
final class CallLoudness: NSObject, @MainActor FlutterStreamHandler {
  private let chunksPerLevel: Int
  private let sound: AudioProcessingAdapter
  private var listener: SoundListener?

  static func register(with messenger: FlutterBinaryMessenger) {
    let sounds = AudioManager.sharedInstance()
    // Without the echo of the voice.
    let microphone = CallLoudness(chunksPerLevel: 5, sound: sounds.capturePostProcessingAdapter)
    // As often as the bubble is drawn, for a mouth that moves with the syllables.
    let voice = CallLoudness(chunksPerLevel: 3, sound: sounds.renderPreProcessingAdapter)
    FlutterEventChannel(name: "apollo/live-microphone-loudness", binaryMessenger: messenger)
      .setStreamHandler(microphone)
    FlutterEventChannel(name: "apollo/live-voice-loudness", binaryMessenger: messenger)
      .setStreamHandler(voice)
  }

  private init(chunksPerLevel: Int, sound: AudioProcessingAdapter) {
    self.chunksPerLevel = chunksPerLevel
    self.sound = sound
  }

  func onListen(
    withArguments arguments: Any?,
    eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    stop()
    let listener = SoundListener(meter: LoudnessMeter(chunksPerLevel: chunksPerLevel)) { level in
      DispatchQueue.main.async { events(level) }
    }
    sound.addProcessing(listener)
    self.listener = listener
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    stop()
    return nil
  }

  private func stop() {
    if let listener { sound.removeProcessing(listener) }
    listener = nil
  }
}

/// WebRTC calls it on its own thread, one chunk after the other.
private final class SoundListener: NSObject, ExternalAudioProcessingDelegate {
  private var meter: LoudnessMeter
  private let onLevel: (Double) -> Void

  init(meter: LoudnessMeter, onLevel: @escaping (Double) -> Void) {
    self.meter = meter
    self.onLevel = onLevel
  }

  func audioProcessingInitialize(withSampleRate sampleRateHz: Int, channels: Int) {}

  func audioProcessingProcess(_ audioBuffer: RTCAudioBuffer) {
    for channel in 0..<audioBuffer.channels {
      meter.hear(
        UnsafeBufferPointer(
          start: audioBuffer.rawBuffer(forChannel: channel), count: audioBuffer.frames))
    }
    if let level = meter.endChunk() { onLevel(level) }
  }

  func audioProcessingRelease() {}
}
