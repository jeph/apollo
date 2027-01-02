import AppKit
import Testing

@MainActor
struct PostedEventTests {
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
