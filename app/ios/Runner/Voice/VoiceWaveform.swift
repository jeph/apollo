import AVFoundation
import Accelerate
import Foundation

#if os(macOS)
  import FlutterMacOS
#else
  import Flutter
#endif

struct VoiceWaveform {
  let file: URL
  let bars: Int

  init?(arguments: Any?) {
    guard let args = arguments as? [String: Any], let path = args["path"] as? String,
      let bars = args["bars"] as? Int, bars > 0
    else { return nil }
    file = URL(fileURLWithPath: path)
    self.bars = bars
  }

  @MainActor
  static func register(with messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "apollo/voice-waveform", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        let waveform = VoiceWaveform(arguments: call.arguments)
        Task { result(await Task.detached { (try? waveform?.levels()) ?? [] }.value) }
      }
  }

  func levels() throws -> [Double] {
    let audio = try AVAudioFile(forReading: file)
    let step = audio.length / AVAudioFramePosition(bars)
    guard step > 0,
      let buffer = AVAudioPCMBuffer(
        pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(step))
    else { return [] }
    return try (0..<bars).map { bar in
      audio.framePosition = AVAudioFramePosition(bar) * step
      try audio.read(into: buffer, frameCount: buffer.frameCapacity)
      guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
      let part = UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength))
      return Double(vDSP.rootMeanSquare(part))
    }
  }
}
