import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// Which key types which character. A German keyboard has the Z where an American one has the Y.
struct KeyboardLayout {
  private let strokes: [String: KeyStroke]

  init(_ data: Data) {
    strokes = data.withUnsafeBytes { bytes in
      guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return [:] }
      return Self.strokes(of: layout)
    }
  }

  func stroke(for character: String) -> KeyStroke? {
    strokes[character]
  }

  private static func strokes(of layout: UnsafePointer<UCKeyboardLayout>) -> [String: KeyStroke] {
    let shift = KeyStroke(named: "shift")?.flags ?? []
    let option = KeyStroke(named: "alt")?.flags ?? []
    let states: [(carbon: Int, flags: CGEventFlags)] = [
      (0, []), (shiftKey, shift), (optionKey, option), (shiftKey | optionKey, [shift, option]),
    ]
    let keypad = kVK_ANSI_KeypadDecimal...kVK_ANSI_Keypad9
    var strokes: [String: KeyStroke] = [:]
    for (carbon, flags) in states {
      for code in 0..<128 where !keypad.contains(code) {
        guard let character = character(of: code, carbon, in: layout), strokes[character] == nil
        else { continue }
        strokes[character] = KeyStroke(code, flags)
      }
    }
    return strokes
  }

  private static func character(
    of code: Int, _ modifiers: Int, in layout: UnsafePointer<UCKeyboardLayout>
  ) -> String? {
    var deadKeys: UInt32 = 0
    var units = [UniChar](repeating: 0, count: 4)
    var length = 0
    let status = UCKeyTranslate(
      layout, UInt16(code), UInt16(kUCKeyActionDown), UInt32(modifiers >> 8),
      UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys,
      units.count, &length, &units)
    guard status == noErr, length > 0 else { return nil }
    return String(decoding: units.prefix(length), as: UTF16.self)
  }
}

extension KeyboardLayout {
  /// The one in use, and the one for shortcuts while that has no Latin letters.
  @MainActor static var current: [KeyboardLayout] {
    [
      TISCopyCurrentKeyboardLayoutInputSource(),
      TISCopyCurrentASCIICapableKeyboardLayoutInputSource(),
    ].compactMap { $0?.takeRetainedValue() }.compactMap(KeyboardLayout.init)
  }

  init?(_ source: TISInputSource) {
    guard let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
    else { return nil }
    self.init(Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data)
  }
}
