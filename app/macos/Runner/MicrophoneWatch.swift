import Cocoa
import FlutterMacOS
import Synchronization
import WebRTC
import flutter_webrtc

/// Notices what ends a call: another microphone or speaker, one that sends nothing any more, and a
/// user who leaves.
///
/// WebRTC could go on with another device. But macOS's sound engine often stays silent then, and
/// after a few changes it hangs. End the call and let the user try again.
@MainActor
final class MicrophoneWatch: NSObject, @MainActor FlutterStreamHandler {
  private enum Event: String {
    case ready, changed, lost
  }

  /// Some headphones come back at once under the same name.
  private static let shortestChange = Duration.milliseconds(300)
  /// macOS changes the microphone and the speaker one after the other.
  private static let settling = Duration.seconds(1)

  private let departure: FlutterMethodChannel
  private let gate = SoundGate()
  private lazy var microphone = Track(gate)
  private lazy var voice = Track(gate)
  private var starts = 0
  /// WebRTC and macOS answer nobody while they open or close a device, which takes seconds.
  private let queue = DispatchQueue(label: "apollo.microphone-watch")
  private var events: FlutterEventSink?
  private var timer: Timer?
  private var silence = MicrophoneSilence()
  private var devices: SoundDevices?
  private var hasChanged = false
  /// Once per call. Opening the microphone may be what changes the devices.
  private var hasReturned = false
  private var changes = 0
  /// Goes up with every call.
  private var turn = 0

  static func register(with messenger: FlutterBinaryMessenger) {
    let watch = MicrophoneWatch(messenger: messenger)
    SoundDevices.listen(on: .main) { MainActor.assumeIsolated { watch.followChange() } }
    FlutterEventChannel(name: "apollo/live-microphone-watch", binaryMessenger: messenger)
      .setStreamHandler(watch)
  }

  private init(messenger: FlutterBinaryMessenger) {
    departure = FlutterMethodChannel(name: "apollo/live-departure", binaryMessenger: messenger)
    super.init()
    // Sleep and fast user switching end Live even while the microphone is opening.
    for name in [
      NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
    ] {
      NSWorkspace.shared.notificationCenter.addObserver(
        self, selector: #selector(leave), name: name, object: nil)
    }
  }

  func onListen(
    withArguments arguments: Any?,
    eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    stop()
    self.events = events
    // The last call can have left some.
    _ = microphone.takeSound()
    let sound = AudioManager.sharedInstance()
    sound.capturePostProcessingAdapter.addProcessing(microphone)
    sound.renderPreProcessingAdapter.addProcessing(voice)
    let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.look() }
    }
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
    let turn = turn
    Task {
      // The last call may still be letting go of its engine.
      await SoundEngines.areGone()
      guard turn == self.turn else { return }
      let devices = await ask { SoundDevices.current }
      guard turn == self.turn else { return }
      self.devices = devices
      starts = SoundEngines.starts
      silence = MicrophoneSilence()
      tell(.ready)
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    stop()
    return nil
  }

  private func stop() {
    guard events != nil else { return }
    events = nil
    turn += 1
    timer?.invalidate()
    timer = nil
    let sound = AudioManager.sharedInstance()
    sound.capturePostProcessingAdapter.removeProcessing(microphone)
    sound.renderPreProcessingAdapter.removeProcessing(voice)
    gate.isClosed = false
    silence = MicrophoneSilence()
    devices = nil
    hasChanged = false
    hasReturned = false
    setSound(isOn: true)
  }

  @objc private func leave(_ notification: Notification) {
    departure.invokeMethod("left", arguments: nil)
  }

  private func tell(_ event: Event) { events?(event.rawValue) }

  private func look() {
    let lost = silence.isLost(
      heard: microphone.takeSound(), hasEngine: SoundEngines.starts != starts,
      isChanging: devices == nil || hasChanged)
    if lost { tell(.lost) }
  }

  private func followChange() {
    guard let devices else { return }
    gate.isClosed = true
    changes += 1
    let (turn, changes) = (turn, changes)
    Task {
      try? await Task.sleep(for: Self.shortestChange)
      let current = await ask { SoundDevices.current }
      guard turn == self.turn, changes == self.changes else { return }
      guard hasChanged || current != devices else {
        gate.isClosed = false
        return
      }
      if !hasChanged {
        hasChanged = true
        // Otherwise WebRTC opens the new device before the call has ended.
        setSound(isOn: false)
      }
      try? await Task.sleep(for: Self.settling)
      // Comes after the sound is off. WebRTC cannot end a call before then.
      let settled = await ask { SoundDevices.current }
      guard turn == self.turn, changes == self.changes else { return }
      guard settled == devices, !hasReturned else {
        self.devices = nil
        return tell(.changed)
      }
      await SoundEngines.areGone()
      guard turn == self.turn, changes == self.changes else { return }
      hasReturned = true
      hasChanged = false
      silence.devicesReturned()
      gate.isClosed = false
      setSound(isOn: true)
    }
  }

  private func setSound(isOn: ObjCBool) {
    let availability = RTCAudioEngineAvailability(
      isInputAvailable: isOn, isOutputAvailable: isOn)
    queue.async {
      FlutterWebRTCPlugin.sharedSingleton()?.peerConnectionFactory?.audioDeviceModule
        .setEngineAvailability(availability)
    }
  }

  private func ask<Answer: Sendable>(_ question: @escaping @Sendable () -> Answer) async -> Answer {
    await withCheckedContinuation { done in
      queue.async { done.resume(returning: question()) }
    }
  }
}

/// WebRTC calls it for each chunk on one track, also those without a sound in them.
private final class Track: NSObject, ExternalAudioProcessingDelegate, Sendable {
  private let gate: SoundGate
  private let hasChunk = Atomic(false)

  init(_ gate: SoundGate) {
    self.gate = gate
  }

  /// Whether anything came since the last time.
  func takeSound() -> Bool { hasChunk.exchange(false, ordering: .relaxed) }

  func audioProcessingInitialize(withSampleRate sampleRateHz: Int, channels: Int) {}

  func audioProcessingProcess(_ audioBuffer: RTCAudioBuffer) {
    hasChunk.store(true, ordering: .relaxed)
    guard gate.isClosed else { return }
    for channel in 0..<audioBuffer.channels {
      gate.pass(
        UnsafeMutableBufferPointer(
          start: audioBuffer.rawBuffer(forChannel: channel), count: audioBuffer.frames))
    }
  }

  func audioProcessingRelease() {}
}
