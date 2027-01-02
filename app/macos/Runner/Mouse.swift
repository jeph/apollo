import AppKit
import Carbon.HIToolbox

@MainActor
final class Mouse {
  enum Button: String {
    case left, right, middle

    var number: CGMouseButton {
      switch self {
      case .left: .left
      case .right: .right
      case .middle: .center
      }
    }

    var pressed: CGEventType {
      switch self {
      case .left: .leftMouseDown
      case .right: .rightMouseDown
      case .middle: .otherMouseDown
      }
    }

    var released: CGEventType {
      switch self {
      case .left: .leftMouseUp
      case .right: .rightMouseUp
      case .middle: .otherMouseUp
      }
    }

    var dragged: CGEventType {
      switch self {
      case .left: .leftMouseDragged
      case .right: .rightMouseDragged
      case .middle: .otherMouseDragged
      }
    }
  }

  /// Apps ignore some of the clicks that come right after the pointer has jumped to its place.
  private static let pauseAfterMoving = Duration.milliseconds(50)

  private let input: OwnInput
  private let limits: PilotLimits
  private var held: [(button: Button, clickCount: Int)] = [] {
    didSet { if held.isEmpty { isDragging = false } }
  }
  private var isDragging = false
  private var canPressFrom = ContinuousClock.now

  init(input: OwnInput, limits: PilotLimits) {
    self.input = input
    self.limits = limits
  }

  private var pointer: CGPoint {
    CGEvent(source: nil)?.location ?? .zero
  }

  func move(to place: DisplayPlace, flags: CGEventFlags) throws(HandsProblem) {
    guard let main = NSScreen.screens.first, let screen = NSScreen.named(place.display) else {
      throw .failed
    }
    let old = pointer
    let new = screen.frame.fromTopLeft(of: main.frame).spot(at: place.point)
    let button = held.last?.button
    let event = CGEvent(
      mouseEventSource: input.source,
      mouseType: button?.dragged ?? .mouseMoved,
      mouseCursorPosition: new,
      mouseButton: button?.number ?? .left
    )
    event?.setDoubleValueField(.mouseEventDeltaX, value: new.x - old.x)
    event?.setDoubleValueField(.mouseEventDeltaY, value: new.y - old.y)
    try input.post(event, flags: flags)
    canPressFrom = .now + Self.pauseAfterMoving
    isDragging = button != nil
  }

  func press(
    _ button: Button, clickCount: Int, flags: CGEventFlags
  ) async throws(HandsProblem) {
    try? await Task.sleep(until: canPressFrom)
    guard !Task.isCancelled else { throw .failed }
    try limits.checkPointer(at: pointer)
    try post(button.pressed, button, clickCount: clickCount, flags: flags)
    held.append((button, clickCount))
  }

  /// Lets go in any case, but drops nothing on what is off limits.
  func release(_ button: Button, clickCount: Int, flags: CGEventFlags) throws(HandsProblem) {
    var problem: HandsProblem?
    if isDragging {
      do { try limits.checkPointer(at: pointer) } catch { problem = error }
    }
    if problem != nil { cancelDrag() }
    try post(button.released, button, clickCount: clickCount, flags: flags)
    held.removeAll { $0.button == button }
    if let problem { throw problem }
  }

  private func cancelDrag() {
    escapes.forEach(input.post)
    isDragging = false
  }

  /// What ends a drag without dropping anything.
  private var escapes: [CGEvent] {
    guard isDragging else { return [] }
    return [true, false].compactMap { isDown in
      input.mark(
        CGEvent(
          keyboardEventSource: input.source, virtualKey: CGKeyCode(kVK_Escape), keyDown: isDown),
        flags: [])
    }
  }

  /// What lets go of every button, and drops nothing.
  var releases: [CGEvent] {
    escapes
      + held.compactMap { button, clickCount in
        input.mark(event(button.released, button, clickCount: clickCount), flags: [])
      }
  }

  func releaseAll() {
    releases.forEach(input.post)
    held = []
  }

  func scroll(right: Double, down: Double, flags: CGEventFlags) throws(HandsProblem) {
    guard let right = Int32(exactly: right.rounded()), let down = Int32(exactly: down.rounded())
    else { throw .failed }
    try limits.checkPointer(at: pointer)
    // A positive number turns the wheel to the left or up.
    let event = CGEvent(
      scrollWheelEvent2Source: input.source,
      units: .pixel,
      wheelCount: 2,
      wheel1: 0 &- down,
      wheel2: 0 &- right,
      wheel3: 0
    )
    try input.post(event, flags: flags)
  }

  private func post(
    _ type: CGEventType, _ button: Button, clickCount: Int, flags: CGEventFlags
  ) throws(HandsProblem) {
    try input.post(event(type, button, clickCount: clickCount), flags: flags)
  }

  private func event(_ type: CGEventType, _ button: Button, clickCount: Int) -> CGEvent? {
    let event = CGEvent(
      mouseEventSource: input.source,
      mouseType: type,
      mouseCursorPosition: pointer,
      mouseButton: button.number
    )
    event?.setIntegerValueField(.mouseEventClickState, value: Int64(clickCount))
    return event
  }
}

extension CGRect {
  /// The place `point` from the top left corner. One on the far edge would already belong to the
  /// display beside this one.
  func spot(at point: CGPoint) -> CGPoint {
    CGPoint(
      x: minX + min(max(point.x, 0), width - 1),
      y: minY + min(max(point.y, 0), height - 1)
    )
  }
}
