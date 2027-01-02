import Carbon.HIToolbox
import CoreGraphics

/// Shortcuts that the user can change in System Settings. The names are those of Dart's
/// `SystemShortcut`.
enum SystemShortcut: String {
  case search, allWindows, showDesktop, previousDesktop, nextDesktop

  private var usual: KeyStroke? {
    let command = KeyStroke(named: "meta")?.flags ?? []
    let control = KeyStroke(named: "control")?.flags ?? []
    return switch self {
    case .search: KeyStroke(named: "space")?.adding(command)
    case .allWindows: KeyStroke(named: "up")?.adding(control)
    case .showDesktop: KeyStroke(named: "f11")
    case .previousDesktop: KeyStroke(named: "left")?.adding(control)
    case .nextDesktop: KeyStroke(named: "right")?.adding(control)
    }
  }

  /// Nil if the user has changed it or turned it off.
  func stroke(among shortcuts: MacShortcuts) -> KeyStroke? {
    guard let usual, shortcuts.areAllOn(usual) else { return nil }
    return usual
  }
}
