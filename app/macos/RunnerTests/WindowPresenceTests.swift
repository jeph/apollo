import Testing

struct WindowPresenceTests {
  @Test("should count a closed window as hidden even while the app is active")
  func closedWindow() {
    #expect(WindowPresence(isAppActive: true, isWindowVisible: false).state == .hidden)
    #expect(WindowPresence(isAppActive: false, isWindowVisible: false).state == .hidden)
  }

  @Test("should only resume while the app is active and its window is visible")
  func visibleWindow() {
    #expect(WindowPresence(isAppActive: true, isWindowVisible: true).state == .resumed)
    #expect(WindowPresence(isAppActive: false, isWindowVisible: true).state == .inactive)
  }

  @Test("should name the states as Flutter's lifecycle channel does")
  func messages() {
    #expect(WindowPresence.State.resumed.rawValue == "AppLifecycleState.resumed")
    #expect(WindowPresence.State.inactive.rawValue == "AppLifecycleState.inactive")
    #expect(WindowPresence.State.hidden.rawValue == "AppLifecycleState.hidden")
  }
}
