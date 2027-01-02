import Carbon.HIToolbox
import Testing

struct SystemShortcutTests {
  private func entry(_ code: Int, _ modifiers: Int, isOn: Bool = true) -> [String: Any] {
    [
      kHISymbolicHotKeyCode: code, kHISymbolicHotKeyModifiers: modifiers,
      kHISymbolicHotKeyEnabled: isOn,
    ]
  }

  @Test("should use the usual shortcut while the user has changed nothing")
  func usual() {
    let shortcuts = MacShortcuts(listed: [entry(kVK_Space, cmdKey)])

    let stroke = SystemShortcut.search.stroke(among: shortcuts)

    #expect(stroke?.code == CGKeyCode(kVK_Space))
    #expect(stroke?.flags.contains(.maskCommand) == true)
  }

  @Test("should have none when the user chose other keys")
  func changed() {
    let shortcuts = MacShortcuts(listed: [entry(kVK_Space, optionKey)])

    #expect(SystemShortcut.search.stroke(among: shortcuts) == nil)
  }

  @Test("should have none when one of two with the same keys is off")
  func turnedOff() {
    let modifiers = controlKey | kEventKeyModifierFnMask
    let shortcuts = MacShortcuts(listed: [
      entry(kVK_RightArrow, modifiers), entry(kVK_RightArrow, modifiers, isOn: false),
    ])

    #expect(SystemShortcut.nextDesktop.stroke(among: shortcuts) == nil)
  }

  @Test("should find the keys of a shortcut that is on, with arrows as the user names them")
  func taken() {
    let arrow = entry(kVK_UpArrow, controlKey | kEventKeyModifierFnMask)
    let shortcuts = MacShortcuts(listed: [arrow, entry(kVK_Space, optionKey, isOn: false)])

    #expect(shortcuts.isAnyOn(keyCode: kVK_UpArrow, modifiers: controlKey))
    #expect(!shortcuts.isAnyOn(keyCode: kVK_Space, modifiers: optionKey))
  }
}
