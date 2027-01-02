import Testing

struct WindowStatesTests {
  @Test("should leave the focus with Apollo's window while the About panel has the keyboard")
  func aboutPanel() {
    let states = WindowStates(isAppActive: true, keyWindow: nil, visibility: ["main": true])

    #expect(states.report == ["main": ["isVisible": true, "hasFocus": true]])
  }

  @Test("should give a closed window no focus, even while the app is active")
  func closedWindow() {
    let states = WindowStates(isAppActive: true, keyWindow: nil, visibility: ["main": false])

    #expect(states.report == ["main": ["isVisible": false, "hasFocus": false]])
  }

  @Test("should give the sheet the focus while another app stays in front")
  func sheetOverAnotherApp() {
    let states = WindowStates(
      isAppActive: false,
      keyWindow: "sheet",
      visibility: ["main": true, "sheet": true]
    )

    #expect(
      states.report == [
        "main": ["isVisible": true, "hasFocus": false],
        "sheet": ["isVisible": true, "hasFocus": true],
      ])
  }

  @Test("should take the focus from every window while the user is in another app")
  func anotherApp() {
    let states = WindowStates(
      isAppActive: false,
      keyWindow: nil,
      visibility: ["main": true, "pip": true]
    )

    #expect(
      states.report == [
        "main": ["isVisible": true, "hasFocus": false],
        "pip": ["isVisible": true, "hasFocus": false],
      ])
  }
}
