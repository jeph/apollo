import AppKit

/// What only the user may touch: Apollo itself and the locked screen.
@MainActor
final class PilotLimits {
  /// The names are those of Dart's `PilotFreedom`.
  enum Freedom: String {
    case use, leave, nothing
  }

  var freedom: Freedom {
    if isLocked || hasFloatingFocus { return .nothing }
    return isApolloInFront ? .leave : .use
  }

  /// One of Apollo's windows over other apps has the keyboard, such as its sheet.
  var hasFloatingFocus: Bool { NSApp.keyWindow?.isFloating == true }

  private var isLocked: Bool {
    guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return true }
    return session["CGSSessionScreenIsLocked"] as? Bool == true
      || session[kCGSessionOnConsoleKey] as? Bool == false
  }

  /// A floating window can have the keyboard while another app stays in front.
  private var isApolloInFront: Bool { isAnyApolloActive || NSApp.keyWindow != nil }

  private var isAnyApolloActive: Bool {
    NSApp.isActive || NSWorkspace.shared.frontmostApplication?.isApollo == true
  }

  func checkKeyboard() throws(HandsProblem) {
    guard !isLocked, !isApolloInFront else { throw .blocked }
  }

  /// A shortcut of macOS leaves Apollo, but would also put away its sheet.
  func checkShortcut() throws(HandsProblem) {
    guard freedom != .nothing else { throw .blocked }
  }

  /// `point` counts from the top left corner of the main display.
  func checkPointer(at point: CGPoint) throws(HandsProblem) {
    guard freedom != .nothing, !isApolloWindow(window(at: point)), !isInOwnMenuBar(point)
    else { throw .blocked }
  }

  func isFloatingWindow(at point: CGPoint) -> Bool {
    NSApp.window(withWindowNumber: window(at: point))?.isFloating == true
  }

  /// The number of the window that would get a click there, whichever app it belongs to.
  private func window(at point: CGPoint) -> Int {
    NSWindow.windowNumber(at: fromBottomLeft(point), belowWindowWithWindowNumber: 0)
  }

  private func isApolloWindow(_ number: Int) -> Bool {
    guard NSApp.window(withWindowNumber: number) == nil else { return true }
    guard let window = CGWindowID(exactly: number),
      let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, window) as? [[CFString: Any]],
      let owner = list.first?[kCGWindowOwnerPID] as? pid_t
    else { return false }
    return NSRunningApplication(processIdentifier: owner)?.isApollo == true
  }

  private func fromBottomLeft(_ point: CGPoint) -> CGPoint {
    CGPoint(x: point.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - point.y)
  }

  private func isInOwnMenuBar(_ point: CGPoint) -> Bool {
    guard isAnyApolloActive, let height = NSApp.mainMenu?.menuBarHeight else { return false }
    let place = fromBottomLeft(point)
    return NSScreen.screens.contains {
      $0.frame.insetBy(dx: 0, dy: -1).contains(place) && place.y > $0.frame.maxY - height
    }
  }
}

extension NSRunningApplication {
  fileprivate var isApollo: Bool { Bundle.isApollo(bundleIdentifier) }
}

extension NSWindow {
  fileprivate var isFloating: Bool { level >= .statusBar }
}
