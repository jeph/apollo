import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import FlutterMacOS

/// Tells Dart what the user does with the mouse and the keyboard, but not which key it was.
@MainActor
final class UserWatch: NSObject, @preconcurrency FlutterStreamHandler {
  private enum Input: String {
    case pointer, button, release, scroll, key

    init?(_ type: CGEventType) {
      switch type {
      case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged: self = .pointer
      case .leftMouseDown, .rightMouseDown, .otherMouseDown: self = .button
      case .scrollWheel: self = .scroll
      case .keyDown, .flagsChanged: self = .key
      default: return nil
      }
    }
  }

  private static let watched: [CGEventType] = [
    .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .leftMouseDown,
    .rightMouseDown, .otherMouseDown, .scrollWheel, .keyDown, .flagsChanged,
  ]

  /// How long macOS can take to count a key.
  private static let countDelay = Duration.milliseconds(1500)

  private let input: OwnInput
  private let limits: PilotLimits
  private let channel: FlutterEventChannel
  private var tap: CFMachPort?
  private var report: FlutterEventSink?
  private var travel = PointerTravel()
  private var check: Timer?
  private var problem: String?
  private var heldButton: CGMouseButton?
  private var protectedKeys: UInt32?

  init(messenger: FlutterBinaryMessenger, input: OwnInput, limits: PilotLimits) {
    self.input = input
    self.limits = limits
    channel = FlutterEventChannel(name: "apollo/user-activity", binaryMessenger: messenger)
    super.init()
    channel.setStreamHandler(self)
  }

  func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    stop()
    report = events
    watch()
    let check = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.watch() }
    }
    RunLoop.main.add(check, forMode: .common)
    self.check = check
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    stop()
    return nil
  }

  private func stop() {
    check?.invalidate()
    check = nil
    report = nil
    problem = nil
    removeTap()
  }

  private func removeTap() {
    if let tap { CFMachPortInvalidate(tap) }
    tap = nil
    protectedKeys = nil
    heldButton = nil
    travel = PointerTravel()
  }

  // The user can give and take the permission at any time. Without it there is a tap too, but it
  // sees nothing.
  private func watch() {
    guard AXIsProcessTrusted() else {
      removeTap()
      return fail("notAllowed")
    }
    if tap == nil {
      guard let new = makeTap() else { return fail("failed") }
      CFRunLoopAddSource(
        CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, new, 0), .commonModes)
      tap = new
    }
    problem = nil
    checkHeldButton()
    checkProtectedKeys()
  }

  private func fail(_ problem: String) {
    guard self.problem != problem else { return }
    self.problem = problem
    report?(FlutterError(code: problem, message: nil, details: nil))
  }

  private func makeTap() -> CFMachPort? {
    CGEvent.tapCreate(
      tap: .cgSessionEventTap,
      place: .headInsertEventTap,
      options: .listenOnly,
      eventsOfInterest: Self.watched.reduce(0) { $0 | 1 << CGEventMask($1.rawValue) },
      callback: { _, type, event, context in
        if let context {
          let watch = Unmanaged<UserWatch>.fromOpaque(context).takeUnretainedValue()
          MainActor.assumeIsolated { watch.see(type, event) }
        }
        return Unmanaged.passUnretained(event)
      },
      userInfo: Unmanaged.passUnretained(self).toOpaque()
    )
  }

  private func see(_ type: CGEventType, _ event: CGEvent) {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
      return
    }
    guard event.getIntegerValueField(.eventSourceUserData) != OwnInput.mark,
      let input = Input(type), !isForFloatingWindow(input, at: event.location)
    else { return }
    let time = Double(event.timestamp) / 1e9
    if input == .button {
      heldButton = CGMouseButton(
        rawValue: UInt32(event.getIntegerValueField(.mouseEventButtonNumber)))
    }
    if input == .pointer, !travel.isFar(at: event.location, time: time) { return }
    tell(input, time: time)
  }

  /// Whoever answers a question of Pilot or uses the sheet doesn't take over.
  private func isForFloatingWindow(_ input: Input, at point: CGPoint) -> Bool {
    switch input {
    case .pointer, .release: false
    case .button, .scroll: limits.isFloatingWindow(at: point)
    case .key: limits.hasFloatingFocus
    }
  }

  // An event of its own could get lost, and Skydive would then wait for ever.
  private func checkHeldButton() {
    guard let heldButton,
      !CGEventSource.buttonState(.combinedSessionState, button: heldButton)
    else { return }
    self.heldButton = nil
    tell(.release, time: ProcessInfo.processInfo.systemUptime)
  }

  // Nobody sees the keys while macOS protects them, but it counts them. Apollo presses none then.
  private func checkProtectedKeys() {
    guard IsSecureEventInputEnabled(), .now - input.lastKey > Self.countDelay else {
      protectedKeys = nil
      return
    }
    let count = CGEventSource.counterForEventType(.hidSystemState, eventType: .keyDown)
    if let protectedKeys, protectedKeys != count, !limits.hasFloatingFocus {
      tell(.key, time: ProcessInfo.processInfo.systemUptime)
    }
    protectedKeys = count
  }

  private func tell(_ input: Input, time: Double) {
    report?(["input": input.rawValue, "seconds": time])
  }
}
