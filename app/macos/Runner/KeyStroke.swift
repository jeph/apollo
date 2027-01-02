import Carbon.HIToolbox
import CoreGraphics
import IOKit.hidsystem

struct KeyStroke: Equatable {
  let code: CGKeyCode
  /// What the key itself adds to events, as the real one does.
  let flags: CGEventFlags

  init(_ code: Int, _ flags: CGEventFlags = []) {
    self.code = CGKeyCode(code)
    self.flags = flags
  }

  /// The names are those of Dart's `SpecialKey`.
  init?(named name: String) {
    guard let stroke = Self.named[name] else { return nil }
    self = stroke
  }

  func adding(_ flags: CGEventFlags) -> KeyStroke {
    KeyStroke(Int(code), self.flags.union(flags))
  }

  var isModifier: Bool { Self.modifiers.contains(code) }

  private static let modifiers: Set<CGKeyCode> = [
    CGKeyCode(kVK_Option), CGKeyCode(kVK_Control), CGKeyCode(kVK_Command), CGKeyCode(kVK_Shift),
    CGKeyCode(kVK_Function),
  ]

  // Some apps only look at the flag of the left or the right key.
  private static func left(_ flag: CGEventFlags, _ side: Int32) -> CGEventFlags {
    [flag, CGEventFlags(rawValue: UInt64(side))]
  }

  private static let arrow: CGEventFlags = [.maskSecondaryFn, .maskNumericPad]

  private static let named: [String: KeyStroke] = [
    "alt": KeyStroke(kVK_Option, left(.maskAlternate, NX_DEVICELALTKEYMASK)),
    "control": KeyStroke(kVK_Control, left(.maskControl, NX_DEVICELCTLKEYMASK)),
    "meta": KeyStroke(kVK_Command, left(.maskCommand, NX_DEVICELCMDKEYMASK)),
    "shift": KeyStroke(kVK_Shift, left(.maskShift, NX_DEVICELSHIFTKEYMASK)),
    "function": KeyStroke(kVK_Function, .maskSecondaryFn),
    "backspace": KeyStroke(kVK_Delete),
    "delete": KeyStroke(kVK_ForwardDelete, .maskSecondaryFn),
    "down": KeyStroke(kVK_DownArrow, arrow),
    "end": KeyStroke(kVK_End, .maskSecondaryFn),
    "enter": KeyStroke(kVK_Return),
    "escape": KeyStroke(kVK_Escape),
    "home": KeyStroke(kVK_Home, .maskSecondaryFn),
    "left": KeyStroke(kVK_LeftArrow, arrow),
    "pageDown": KeyStroke(kVK_PageDown, .maskSecondaryFn),
    "pageUp": KeyStroke(kVK_PageUp, .maskSecondaryFn),
    "right": KeyStroke(kVK_RightArrow, arrow),
    "space": KeyStroke(kVK_Space),
    "tab": KeyStroke(kVK_Tab),
    "up": KeyStroke(kVK_UpArrow, arrow),
    "f1": KeyStroke(kVK_F1, .maskSecondaryFn),
    "f2": KeyStroke(kVK_F2, .maskSecondaryFn),
    "f3": KeyStroke(kVK_F3, .maskSecondaryFn),
    "f4": KeyStroke(kVK_F4, .maskSecondaryFn),
    "f5": KeyStroke(kVK_F5, .maskSecondaryFn),
    "f6": KeyStroke(kVK_F6, .maskSecondaryFn),
    "f7": KeyStroke(kVK_F7, .maskSecondaryFn),
    "f8": KeyStroke(kVK_F8, .maskSecondaryFn),
    "f9": KeyStroke(kVK_F9, .maskSecondaryFn),
    "f10": KeyStroke(kVK_F10, .maskSecondaryFn),
    "f11": KeyStroke(kVK_F11, .maskSecondaryFn),
    "f12": KeyStroke(kVK_F12, .maskSecondaryFn),
  ]
}
