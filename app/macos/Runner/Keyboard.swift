import AppKit
import Carbon.HIToolbox
import CoreGraphics

@MainActor
final class Keyboard {
  enum Key: Equatable {
    /// One of `KeyStroke`'s names.
    case special(String)
    case character(String)
  }

  private typealias Held = (key: Key, stroke: KeyStroke)

  private static let pauseBetweenCharacters = Duration.milliseconds(5)

  private let input: OwnInput
  private let limits: PilotLimits
  private var held: [Held] = []

  init(input: OwnInput, limits: PilotLimits) {
    self.input = input
    self.limits = limits
  }

  /// What the keys that are down add to clicks, scrolling and other keys.
  var flags: CGEventFlags { Self.flags(of: held) }

  private static func flags(of held: [Held]) -> CGEventFlags {
    held.reduce(into: []) { flags, key in
      if key.stroke.isModifier { flags.formUnion(key.stroke.flags) }
    }
  }

  func press(_ key: Key) throws(HandsProblem) {
    guard !held.contains(where: { $0.key == key }) else { return }
    let stroke = try stroke(for: key)
    try post(stroke, isDown: true, flags: flags.union(stroke.flags))
    held.append((key, stroke))
  }

  func release(_ key: Key) throws(HandsProblem) {
    guard let index = held.firstIndex(where: { $0.key == key }) else { return }
    let stroke = held.remove(at: index).stroke
    guard let event = release(of: stroke, whileHolding: held) else { throw .failed }
    input.post(event)
  }

  private func release(of stroke: KeyStroke, whileHolding held: [Held]) -> CGEvent? {
    let flags = Self.flags(of: held)
    return input.mark(
      event(stroke, isDown: false), flags: stroke.isModifier ? flags : flags.union(stroke.flags))
  }

  func use(_ shortcut: SystemShortcut) throws(HandsProblem) {
    try limits.checkShortcut()
    guard !IsSecureEventInputEnabled() else { throw .protectedInput }
    guard let shortcuts = MacShortcuts.current else { throw .failed }
    guard let stroke = shortcut.stroke(among: shortcuts) else { throw .unsupported }
    try post(stroke, isDown: true, flags: stroke.flags)
    try post(stroke, isDown: false, flags: stroke.flags)
  }

  /// What lets go of every key, the last one first.
  var releases: [CGEvent] {
    held.indices.reversed().compactMap { index in
      release(of: held[index].stroke, whileHolding: Array(held[..<index]))
    }
  }

  func releaseAll() {
    releases.forEach(input.post)
    held = []
  }

  func type(_ text: String) async throws(HandsProblem) {
    let app = NSWorkspace.shared.frontmostApplication?.processIdentifier
    for character in text {
      guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app else {
        throw .failed
      }
      try typeOne(character)
      try? await Task.sleep(for: Self.pauseBetweenCharacters)
      guard !Task.isCancelled else { throw .failed }
    }
  }

  private func typeOne(_ character: Character) throws(HandsProblem) {
    try checkFocus()
    let stroke: KeyStroke
    var units: [UniChar] = []
    switch character {
    case "\n", "\r\n", "\r": stroke = KeyStroke(kVK_Return)
    case "\t": stroke = KeyStroke(kVK_Tab)
    default:
      stroke = KeyStroke(0)
      units = Array(String(character).utf16)
    }
    for isDown in [true, false] {
      let event = event(stroke, isDown: isDown)
      if !units.isEmpty {
        event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
      }
      try input.post(event, flags: [])
    }
  }

  private func checkFocus() throws(HandsProblem) {
    try limits.checkKeyboard()
    guard !IsSecureEventInputEnabled() else { throw .protectedInput }
  }

  private func stroke(for key: Key) throws(HandsProblem) -> KeyStroke {
    try checkFocus()
    let stroke: KeyStroke? =
      switch key {
      case .special(let name): KeyStroke(named: name)
      case .character(let character): stroke(typing: character)
      }
    guard let stroke else { throw .unsupported }
    return stroke
  }

  /// A shortcut with Command and N has no Shift, even if it is called ⌘N.
  private func stroke(typing character: String) -> KeyStroke? {
    let isShortcut = !flags.isDisjoint(with: [.maskCommand, .maskControl])
    let wanted = isShortcut ? character.lowercased() : character
    return KeyboardLayout.current.lazy.compactMap { $0.stroke(for: wanted) }.first
  }

  private func post(
    _ stroke: KeyStroke, isDown: Bool, flags: CGEventFlags
  ) throws(HandsProblem) {
    try input.post(event(stroke, isDown: isDown), flags: flags)
  }

  private func event(_ stroke: KeyStroke, isDown: Bool) -> CGEvent? {
    CGEvent(keyboardEventSource: input.source, virtualKey: stroke.code, keyDown: isDown)
  }
}
