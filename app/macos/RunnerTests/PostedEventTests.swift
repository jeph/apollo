import AppKit
import Testing

@MainActor
struct PostedEventTests {
  @Test("should deliver each hover to the floating view once, but none from Pilot")
  func hover() throws {
    _ = NSApplication.shared
    let shape = try #require(ClickableShape([] as [[String: Double]]))
    let catcher = ClickCatcher(shape: shape)
    let panel = NSPanel()
    let observer = HoverObserver()
    observer.view = NSView()
    panel.contentViewController = observer
    catcher.serve(panel)

    let first = try move(to: 30, source: 0)
    let second = try move(to: 35, source: getppid())
    catcher.sendEvent(first)
    catcher.sendEvent(try move(to: 100, source: getpid()))
    catcher.sendEvent(second)

    #expect(observer.moves == [first.locationInWindow, second.locationInWindow])
  }

  private func move(to horizontal: CGFloat, source: pid_t) throws -> NSEvent {
    let move = try #require(
      CGEvent(
        mouseEventSource: nil, mouseType: .mouseMoved,
        mouseCursorPosition: CGPoint(x: horizontal, y: 20), mouseButton: .left))
    move.setIntegerValueField(.eventSourceUnixProcessID, value: Int64(source))
    return try #require(NSEvent(cgEvent: move))
  }

  private final class HoverObserver: NSViewController {
    var moves: [CGPoint] = []

    override func mouseMoved(with event: NSEvent) {
      moves.append(event.locationInWindow)
    }
  }

  @Test(arguments: [(getpid(), true), (0, false), (getppid(), false)])
  func shouldTellApollosOwnClicksFromOthers(process: pid_t, isFromApollo: Bool) throws {
    let click = try #require(
      CGEvent(
        mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: .zero,
        mouseButton: .left))
    click.setIntegerValueField(.eventSourceUnixProcessID, value: Int64(process))

    let event = try #require(NSEvent(cgEvent: click))
    #expect(event.isFromApollo == isFromApollo)
  }
}
