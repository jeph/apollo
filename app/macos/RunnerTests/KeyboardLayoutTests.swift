import Carbon.HIToolbox
import Testing

@MainActor
struct KeyboardLayoutTests {
  @Test(
    "should find keys where the layout has them",
    arguments: [("US", 16, 6), ("German", 6, 16)]
  )
  func swapped(name: String, yKey: Int, zKey: Int) throws {
    let layout = try layout(name)

    #expect(layout.stroke(for: "y") == KeyStroke(yKey))
    #expect(layout.stroke(for: "z") == KeyStroke(zKey))
  }

  @Test("should name the modifiers a character needs, and prefer the key that needs none")
  func modifiers() throws {
    let american = try layout("US")
    let german = try layout("German")

    #expect(american.stroke(for: "+")?.flags.contains(.maskShift) == true)
    #expect(german.stroke(for: "+") == KeyStroke(kVK_ANSI_RightBracket))
    #expect(german.stroke(for: "@")?.code == CGKeyCode(kVK_ANSI_L))
    #expect(german.stroke(for: "@")?.flags.contains(.maskAlternate) == true)
  }

  @Test("should never use the keys of a number pad")
  func numberPad() throws {
    let layout = try layout("US")

    #expect(layout.stroke(for: "7") == KeyStroke(kVK_ANSI_7))
    #expect(layout.stroke(for: "*")?.code == CGKeyCode(kVK_ANSI_8))
  }

  @Test("should have no key for a letter of another script")
  func otherScript() throws {
    #expect(try layout("Russian").stroke(for: "c") == nil)
  }

  private func layout(_ name: String) throws -> KeyboardLayout {
    let wanted = [kTISPropertyInputSourceID as String: "com.apple.keylayout.\(name)"]
    let found = TISCreateInputSourceList(wanted as CFDictionary, true)?.takeRetainedValue()
    let source = try #require((found as? [TISInputSource])?.first)
    return try #require(KeyboardLayout(source))
  }
}
