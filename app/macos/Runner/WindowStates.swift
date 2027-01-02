struct WindowStates {
  static let main = "main"

  var isAppActive = false
  // Nil while none of the reported windows has the keyboard.
  var keyWindow: String?
  var visibility: [String: Bool] = [:]

  // A file dialog, an update or the About panel leaves the focus with Apollo's own window.
  private var focused: String? { keyWindow ?? (isAppActive ? Self.main : nil) }

  var report: [String: [String: Bool]] {
    Dictionary(
      uniqueKeysWithValues: visibility.map { name, isVisible in
        (name, ["isVisible": isVisible, "hasFocus": isVisible && name == focused])
      })
  }
}
