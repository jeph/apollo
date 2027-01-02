import AppKit

/// Takes the clicks for a floating window, which lets all of them through itself.
///
/// A Flutter view takes every click in its window, also where nothing is drawn. macOS only finds
/// the shape of what AppKit draws, so this window draws it below the other one, too faint to see.
final class ClickCatcher: NSPanel {
  /// Something in a floating window is pressed. Flutter knows only one mouse, so if any of its views
  /// then heard that the mouse came or went, that would cancel the press.
  fileprivate(set) static var isPressed = false

  private let catcher: ClickCatcherView

  init(shape: ClickableShape) {
    catcher = ClickCatcherView(shape: shape)
    super.init(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    contentView = catcher
    acceptsMouseMovedEvents = !shape.isEmpty
  }

  override var canBecomeKey: Bool { false }

  /// Pilot clicks for Hermes, who must not answer his own questions.
  override func sendEvent(_ event: NSEvent) {
    guard !event.isFromApollo else { return }
    // AppKit can skip the tracking area's mouseMoved on re-entry, even though the
    // panel still receives the move. Forward it here only, never through both paths.
    guard event.type == .mouseMoved else { return super.sendEvent(event) }
    catcher.mouseMoved(with: event)
  }

  func serve(_ panel: NSPanel) {
    catcher.panel = panel
  }

  func setShape(_ shape: ClickableShape) {
    catcher.shape = shape
    acceptsMouseMovedEvents = !shape.isEmpty
  }

  func cancelPress() {
    catcher.cancelPress()
  }

  func takeFiles(_ dragged: @escaping (FileDrag) -> Void) {
    catcher.dragged = dragged
    catcher.registerForDraggedTypes(ReceivedFiles.types)
  }

  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
}

/// Places are from the top left corner of the window.
enum FileDrag {
  case moved(CGPoint)
  case left
  case dropped(CGPoint, ReceivedFiles)
}

private final class ClickCatcherView: NSView {
  private static let opacity = 0.01

  var shape: ClickableShape {
    didSet { needsDisplay = true }
  }
  weak var panel: NSPanel?
  var dragged: (FileDrag) -> Void = { _ in }
  private var press: (event: NSEvent, mouse: CGPoint)? {
    didSet { ClickCatcher.isPressed = press != nil }
  }
  /// The mouse left during the press, because the window lags behind it or stays.
  private var exit: NSEvent?
  private var target: NSViewController? { panel?.contentViewController }

  init(shape: ClickableShape) {
    self.shape = shape
    super.init(frame: .zero)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }

  override var isFlipped: Bool { true }

  override func draw(_ dirtyRect: NSRect) {
    NSColor.black.withAlphaComponent(Self.opacity).setFill()
    shape.fill()
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited],
        owner: self
      ))
  }

  /// Flutter would wait for the button to come up before it takes another press.
  func cancelPress() {
    guard let press else { return }
    self.press = nil
    // A press that ends far away clicks nothing.
    let away = CGPoint(x: -10_000, y: -10_000)
    press.event.moved(to: away, type: .leftMouseUp).map { target?.mouseUp(with: $0) }
    leaveAfterPress()
  }

  private func leaveAfterPress() {
    exit.map { target?.mouseExited(with: $0) }
    exit = nil
  }

  /// The window can move during a press. To Flutter that would look like a mouse that moves away
  /// from what it pressed, so only the way of the mouse on the screen counts.
  private func sincePress(_ event: NSEvent) -> NSEvent? {
    guard let press, let mouse = event.cgEvent?.unflippedLocation else { return nil }
    let location = CGPoint(
      x: press.event.locationInWindow.x + mouse.x - press.mouse.x,
      y: press.event.locationInWindow.y + mouse.y - press.mouse.y
    )
    return event.moved(to: location, type: event.type)
  }

  override func mouseDown(with event: NSEvent) {
    let press = inShape(event)
    self.press = event.cgEvent.map { (press, $0.unflippedLocation) }
    panel?.becomeKeyIfAllowed()
    target?.mouseDown(with: press)
  }

  /// macOS found the shape where it was on the screen. When the window moves, it is already a bit
  /// further here, and the mouse would be beside it.
  private func inShape(_ event: NSEvent) -> NSEvent {
    let here = convert(event.locationInWindow, from: nil)
    let point = convert(shape.nearest(to: here), to: nil)
    return event.moved(to: point, type: event.type) ?? event
  }

  override func mouseDragged(with event: NSEvent) {
    sincePress(event).map { target?.mouseDragged(with: $0) }
  }

  override func mouseUp(with event: NSEvent) {
    sincePress(event).map { target?.mouseUp(with: $0) }
    press = nil
    leaveAfterPress()
  }

  override func rightMouseDown(with event: NSEvent) {
    panel?.becomeKeyIfAllowed()
    target?.rightMouseDown(with: event)
  }

  override func rightMouseDragged(with event: NSEvent) { target?.rightMouseDragged(with: event) }
  override func rightMouseUp(with event: NSEvent) { target?.rightMouseUp(with: event) }

  // AppKit can send the same move to two overlapping panels. When Pip flies into
  // the sheet, his empty window mustn't take the pointer back from the chat row.
  private var tracksMouse: Bool { !shape.isEmpty && !ClickCatcher.isPressed }

  override func mouseMoved(with event: NSEvent) {
    if tracksMouse { target?.mouseMoved(with: event) }
  }

  override func mouseEntered(with event: NSEvent) {
    exit = nil
    if tracksMouse { target?.mouseEntered(with: event) }
  }

  override func mouseExited(with event: NSEvent) {
    if press != nil {
      exit = event
    } else if !ClickCatcher.isPressed {
      target?.mouseExited(with: event)
    }
  }

  override func scrollWheel(with event: NSEvent) { target?.scrollWheel(with: event) }

  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    draggingUpdated(sender)
  }

  override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    dragged(.moved(convert(sender.draggingLocation, from: nil)))
    return .copy
  }

  override func draggingExited(_ sender: NSDraggingInfo?) { dragged(.left) }

  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let place = convert(sender.draggingLocation, from: nil)
    dragged(.dropped(place, ReceivedFiles(sender.draggingPasteboard)))
    panel?.becomeKeyIfAllowed()
    return true
  }
}

extension NSPanel {
  func becomeKeyIfAllowed() {
    if canBecomeKey { makeKey() }
  }
}

extension NSEvent {
  fileprivate func moved(to location: CGPoint, type: NSEvent.EventType) -> NSEvent? {
    NSEvent.mouseEvent(
      with: type,
      location: location,
      modifierFlags: modifierFlags,
      timestamp: timestamp,
      windowNumber: windowNumber,
      context: nil,
      eventNumber: eventNumber,
      clickCount: clickCount,
      pressure: pressure
    )
  }
}
