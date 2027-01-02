import Carbon.HIToolbox
import CoreGraphics

/// The shortcuts that the user can change in System Settings, as macOS lists them. It doesn't say
/// what each of them does.
struct MacShortcuts {
  private static let modifiers: [(flag: CGEventFlags, carbon: Int)] = [
    (.maskAlternate, optionKey), (.maskCommand, cmdKey), (.maskControl, controlKey),
    (.maskShift, shiftKey), (.maskSecondaryFn, kEventKeyModifierFnMask),
  ]

  private let listed: [[String: Any]]

  init(listed: [[String: Any]]) {
    self.listed = listed
  }

  static var current: MacShortcuts? {
    var list: Unmanaged<CFArray>?
    guard CopySymbolicHotKeys(&list) == noErr,
      let listed = list?.takeRetainedValue() as? [[String: Any]]
    else { return nil }
    return MacShortcuts(listed: listed)
  }

  func isAnyOn(keyCode: Int, modifiers: Int) -> Bool {
    // Arrows and function keys, which only macOS lists with fn.
    let listed = keyCode < kVK_F5 ? modifiers : modifiers | kEventKeyModifierFnMask
    return areOn(keyCode: keyCode, modifiers: listed).contains(true)
  }

  /// Several can have the same keys, such as the next desktop and a window on the right half. Then
  /// any of them that is off could be the one that was meant.
  func areAllOn(_ stroke: KeyStroke) -> Bool {
    let modifiers = Self.modifiers.reduce(0) {
      stroke.flags.contains($1.flag) ? $0 | $1.carbon : $0
    }
    let areOn = areOn(keyCode: Int(stroke.code), modifiers: modifiers)
    return !areOn.isEmpty && !areOn.contains(false)
  }

  private func areOn(keyCode: Int, modifiers: Int) -> [Bool] {
    listed.filter {
      $0[kHISymbolicHotKeyCode] as? Int == keyCode
        && $0[kHISymbolicHotKeyModifiers] as? Int == modifiers
    }.map { $0[kHISymbolicHotKeyEnabled] as? Bool == true }
  }
}
