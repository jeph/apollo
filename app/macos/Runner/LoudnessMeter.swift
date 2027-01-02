import Accelerate

/// Reports the loudest sample of every few chunks, from 0 to 1, and lasting silence once. WebRTC
/// hands over 10 milliseconds of sound at a time. Android's meter reports the same values.
struct LoudnessMeter {
  /// WebRTC's samples are fractional, but on the scale of 16-bit ones.
  private static let loudestSample: Float = 32_767
  /// 60 decibels below the loudest sample, where nobody hears anything next to speech.
  private static let inaudibleSample = loudestSample / 1_000

  private let chunksPerLevel: Int
  private var loudest: Float = 0
  private var chunks = 0
  private var isSilent = false

  init(chunksPerLevel: Int) {
    self.chunksPerLevel = chunksPerLevel
  }

  mutating func hear(_ samples: UnsafeBufferPointer<Float>) {
    loudest = max(loudest, vDSP.maximumMagnitude(samples))
  }

  /// Returns the level when one is due.
  mutating func endChunk() -> Double? {
    chunks += 1
    guard chunks == chunksPerLevel else { return nil }
    let level = min(loudest / Self.loudestSample, 1)
    let wasSilent = isSilent
    isSilent = loudest < Self.inaudibleSample
    loudest = 0
    chunks = 0
    guard isSilent else { return Double(level) }
    return wasSilent ? nil : 0
  }
}
