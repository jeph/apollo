import Cocoa
import FlutterMacOS

@MainActor
final class Displays: NSObject {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "apollo/displays", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return }
      switch call.method {
      case "layout": result(layout())
      case "pointer": result(pointer())
      default: ApolloMethodNotImplemented(result)
      }
    }
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(displaysDidChange),
      name: NSApplication.didChangeScreenParametersNotification,
      object: nil
    )
  }

  @objc private func displaysDidChange(_ notification: Notification) {
    let layout = layout()
    // While the last display goes away, there can be none for a moment.
    guard !layout.isEmpty else { return }
    channel.invokeMethod("changed", arguments: layout)
  }

  private func layout() -> [[String: Any]] {
    let screens = NSScreen.screens
    guard let main = screens.first else { return [] }
    return screens.compactMap { screen in
      guard let display = screen.displayID else { return nil }
      let place = screen.frame.fromTopLeft(of: main.frame)
      let free = screen.visibleFrame.fromTopLeft(of: screen.frame)
      return [
        "id": display,
        "left": place.minX,
        "top": place.minY,
        "width": place.width,
        "height": place.height,
        "freeLeft": free.minX,
        "freeTop": free.minY,
        "freeRight": free.maxX,
        "freeBottom": free.maxY,
      ]
    }
  }

  private func pointer() -> [String: Any]? {
    let mouse = NSEvent.mouseLocation
    let screens = NSScreen.screens
    guard
      let screen = screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
        ?? screens.first,
      let display = screen.displayID
    else { return nil }
    return [
      "display": display, "x": mouse.x - screen.frame.minX, "y": screen.frame.maxY - mouse.y,
    ]
  }
}
