/// The windows that Flutter draws. [main] is Apollo's own, and always there,
/// even while it is closed. Each of the others floats above those before it,
/// also when one of those takes the keyboard.
enum AppWindow {
  main,
  ink,
  sheet,
  dropTarget,
  beside,
  pip,
  message,
  pilotBanner,
  pilotQuestion,
}

/// `isVisible` is false for a window that is closed, minimised or completely
/// covered. At most one window has the keyboard, and only a visible one.
typedef AppWindowState = ({bool isVisible, bool hasFocus});
