import AppKit
import Testing

@MainActor
struct PostedEventTests {
  @Test("should deliver a hover once and ignore Pilot and the empty window Pip left behind")
  func hover() throws {
    _ = NSApplication.shared
    let shape = try #require(
      ClickableShape([
        ["left": 0.0, "top": 0.0, "width": 80.0, "height": 80.0, "cornerRadius": 0.0]
      ]))
    let empty = try #require(ClickableShape([] as [[String: Double]]))
    let catcher = ClickCatcher(shape: shape)
    let panel = NSPanel()
    let observer = HoverObserver()
    observer.view = NSView()
    panel.contentViewController = observer
    catcher.serve(panel)

    let first = try move(to: 30, source: 0)
    let second = try move(to: 35, source: getppid())
    catcher.sendEvent(first)
    catcher.sendEvent(try move(to: 32, source: getpid()))
    catcher.setShape(empty)
    catcher.sendEvent(try move(to: 33, source: 0))
    catcher.setShape(shape)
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
