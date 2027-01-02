import Testing

struct MicrophoneSilenceTests {
  @Test("should let Pilot wait for screen sharing before it opens the microphone")
  func permissionBeforeSound() {
    var silence = MicrophoneSilence()
    for _ in 0..<60 {
      let lost = silence.isLost(heard: false, hasEngine: false, isChanging: false)
      #expect(!lost)
    }
    for _ in 0..<9 {
      let lost = silence.isLost(heard: false, hasEngine: true, isChanging: false)
      #expect(!lost)
    }
    let lost = silence.isLost(heard: false, hasEngine: true, isChanging: false)
    #expect(lost)
  }

  @Test("should notice when a running call loses its microphone, even if the engine stops")
  func stopped() {
    var silence = MicrophoneSilence()
    let first = silence.isLost(heard: true, hasEngine: true, isChanging: false)
    #expect(!first)
    for _ in 0..<9 {
      let lost = silence.isLost(heard: false, hasEngine: false, isChanging: false)
      #expect(!lost)
    }
    let lost = silence.isLost(heard: false, hasEngine: false, isChanging: false)
    #expect(lost)
  }

  @Test("should give up when the old devices return but their engine fails to start")
  func noRestart() {
    var silence = MicrophoneSilence()
    let first = silence.isLost(heard: false, hasEngine: true, isChanging: false)
    #expect(!first)
    for _ in 0..<12 {
      let lost = silence.isLost(heard: false, hasEngine: false, isChanging: true)
      #expect(!lost)
    }
    silence.devicesReturned()
    for _ in 0..<9 {
      let lost = silence.isLost(heard: false, hasEngine: false, isChanging: false)
      #expect(!lost)
    }
    let lost = silence.isLost(heard: false, hasEngine: false, isChanging: false)
    #expect(lost)
  }

  @Test("should blank both sides during a change and leave muted samples silent on return")
  func silenceBothWays() {
    let gate = SoundGate()
    var microphone: [Float] = [4, 7]
    var voice: [Float] = [-8, 3]
    gate.isClosed = true
    microphone.withUnsafeMutableBufferPointer { gate.pass($0) }
    voice.withUnsafeMutableBufferPointer { gate.pass($0) }
    #expect(microphone == [0, 0])
    #expect(voice == [0, 0])
    gate.isClosed = false
    voice = [5, 9]
    microphone.withUnsafeMutableBufferPointer { gate.pass($0) }
    voice.withUnsafeMutableBufferPointer { gate.pass($0) }
    #expect(microphone == [0, 0])
    #expect(voice == [5, 9])
  }

  @Test("should give up on a device change that never finishes")
  func changing() {
    var silence = MicrophoneSilence()
    for _ in 0..<29 {
      let lost = silence.isLost(heard: false, hasEngine: false, isChanging: true)
      #expect(!lost)
    }
    let lost = silence.isLost(heard: false, hasEngine: false, isChanging: true)
    #expect(lost)
  }
}
