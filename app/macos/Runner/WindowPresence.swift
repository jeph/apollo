struct WindowPresence {
  enum State: String {
    case resumed = "AppLifecycleState.resumed"
    case inactive = "AppLifecycleState.inactive"
    case hidden = "AppLifecycleState.hidden"
  }

  var isAppActive = false
  var isWindowVisible = false

  var state: State {
    guard isWindowVisible else { return .hidden }
    return isAppActive ? .resumed : .inactive
  }
}
