import CoreGraphics
import Testing

struct OwnInputTests {
  @Test("should give Select All time to take effect even after both keys are up")
  func replaceSelection() {
    var focus = OwnInput.Focus()
    let start = focus.canTypeFrom

    focus.posted(.flagsChanged, flags: .maskCommand, at: start)
    focus.posted(.keyDown, flags: .maskCommand, at: start)
    focus.posted(.keyUp, flags: .maskCommand, at: start + .milliseconds(1))
    focus.posted(.flagsChanged, flags: [], at: start + .milliseconds(2))

    #expect(focus.canTypeFrom == start + .milliseconds(100))
  }

  @Test("should refuse to type in an app that took focus while a shortcut was settling")
  @MainActor
  func changedTarget() async {
    var focus = OwnInput.Focus()
    let start = ContinuousClock.now - .seconds(1)
    focus.posted(.keyDown, flags: .maskCommand, at: start)
    var apps = [pid_t(42), pid_t(87)].makeIterator()

    await #expect(throws: HandsProblem.failed) {
      try await focus.wait(from: start) { apps.next() }
    }
  }

  @Test("should give a click time to change the target even after a shortcut")
  @MainActor
  func click() async throws {
    var focus = OwnInput.Focus()
    let start = ContinuousClock.now - .seconds(1)
    focus.posted(.keyDown, flags: .maskCommand, at: start)
    focus.posted(.leftMouseUp, flags: [], at: start)
    var apps = [pid_t(42), pid_t(87)].makeIterator()

    try await focus.wait(from: start) { apps.next() }

    #expect(focus.canTypeFrom == start + .milliseconds(300))
  }

  @Test("should not pause between ordinary letters or while putting down a modifier")
  func ordinaryKeys() {
    var focus = OwnInput.Focus()
    let start = focus.canTypeFrom

    focus.posted(.keyDown, flags: [], at: start)
    focus.posted(.keyUp, flags: [], at: start + .milliseconds(1))
    focus.posted(.flagsChanged, flags: .maskCommand, at: start + .milliseconds(2))

    #expect(focus.canTypeFrom == start)
  }
}
