import AppKit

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
  private var held: [(button: Button, clickCount: Int)] = []
  private var canPressFrom = ContinuousClock.now

  init(input: OwnInput) {
    self.input = input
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
  }

  func press(
    _ button: Button, clickCount: Int, flags: CGEventFlags
  ) async throws(HandsProblem) {
    try? await Task.sleep(until: canPressFrom)
    guard !Task.isCancelled else { throw .failed }
    try post(button.pressed, button, clickCount: clickCount, flags: flags)
    held.append((button, clickCount))
  }

  func release(_ button: Button, clickCount: Int, flags: CGEventFlags) throws(HandsProblem) {
    try post(button.released, button, clickCount: clickCount, flags: flags)
    held.removeAll { $0.button == button }
  }

  func releaseAll() {
    for (button, clickCount) in held {
      try? release(button, clickCount: clickCount, flags: [])
    }
    held = []
  }

  func scroll(right: Double, down: Double, flags: CGEventFlags) throws(HandsProblem) {
    guard let right = Int32(exactly: right.rounded()), let down = Int32(exactly: down.rounded())
    else { throw .failed }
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
    let event = CGEvent(
      mouseEventSource: input.source,
      mouseType: type,
      mouseCursorPosition: pointer,
      mouseButton: button.number
    )
    event?.setIntegerValueField(.mouseEventClickState, value: Int64(clickCount))
    try input.post(event, flags: flags)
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
