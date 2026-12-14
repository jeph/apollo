import AppKit
import IOKit.hidsystem
import Testing

@MainActor
struct PasteShortcutTests {
  @Test("should supply a left Command key for synthetic paste without changing the original")
  func syntheticPaste() throws {
    let original = try event(.command)
    let paste = original.resolvingPasteCommandKey
    let leftCommand = NSEvent.ModifierFlags(rawValue: UInt(NX_DEVICELCMDKEYMASK))

    #expect(paste.modifierFlags == original.modifierFlags.union(leftCommand))
    #expect(paste.keyCode == original.keyCode)
    #expect(!original.modifierFlags.contains(leftCommand))
  }

  @Test("should preserve a physical right Command key when pasting")
  func physicalPaste() throws {
    let rightCommand = NSEvent.ModifierFlags(rawValue: UInt(NX_DEVICERCMDKEYMASK))
    let original = try event([.command, rightCommand])

    #expect(original.resolvingPasteCommandKey === original)
  }

  @Test("should leave other shortcuts and unmodified typing alone")
  func otherKeys() throws {
    let plain = try event([])
    let modified = try event([.command, .shift])
    let copy = try event(.command, character: "c", keyCode: 8)

    #expect(plain.resolvingPasteCommandKey === plain)
    #expect(modified.resolvingPasteCommandKey === modified)
    #expect(copy.resolvingPasteCommandKey === copy)
  }

  private func event(
    _ flags: NSEvent.ModifierFlags,
    character: String = "v",
    keyCode: UInt16 = 9
  ) throws -> NSEvent {
    try #require(
      NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: flags,
        timestamp: 1,
        windowNumber: 0,
        context: nil,
        characters: character,
        charactersIgnoringModifiers: character,
        isARepeat: false,
        keyCode: keyCode
      )
    )
  }
}
