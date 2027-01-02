import Testing

struct LoudnessMeterTests {
  @Test("should report the loudest sample of every 5 chunks")
  func loudestSample() {
    #expect(levels(of: [[0], [0], [100, 16_383.5, -200], [0], [0]]) == [0.5])
  }

  @Test("should wait for all 5 chunks")
  func unfinishedLevel() {
    #expect(levels(of: [[16_383.5], [0], [0], [0]]) == [])
  }

  @Test("should hear both halves of a wave")
  func negativeSamples() {
    #expect(levels(of: [[100, -16_383.5]] + silence(4)) == [0.5])
  }

  @Test("should report lasting silence once until the next sound")
  func lastingSilence() {
    #expect(levels(of: silence(20) + [[16_383.5]] + silence(14)) == [0, 0.5, 0])
  }

  @Test("should take noise that nobody hears for silence")
  func inaudibleNoise() {
    let noise = [[Float]](repeating: [30, -30], count: 20)
    #expect(levels(of: noise + [[16_383.5]] + noise) == [0, 0.5, 0])
  }

  @Test("should not report more than full loudness")
  func clippedSound() {
    #expect(levels(of: [[-40_000]] + silence(4)) == [1])
  }

  private func silence(_ chunks: Int) -> [[Float]] {
    Array(repeating: [0, 0], count: chunks)
  }

  private func levels(of chunks: [[Float]]) -> [Double] {
    var meter = LoudnessMeter(chunksPerLevel: 5)
    return chunks.compactMap { samples in
      samples.withUnsafeBufferPointer { meter.hear($0) }
      return meter.endChunk()
    }
  }
}
