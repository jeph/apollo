import Cocoa
import FlutterMacOS

/// The Flutter views of Apollo's further windows.
@MainActor
protocol WindowViews: AnyObject {
  /// Fills the panel. True after the first picture, and false when it can't be shown.
  func showView(for window: String, in panel: NSWindow) async -> Bool
  func removeView(for window: String) async
}

extension AppViews: WindowViews {}

@MainActor
final class FloatingWindows: NSObject, NSWindowDelegate {
  private let channel: FlutterMethodChannel
  private let views: WindowViews
  private var panels: [String: FloatingPanel] = [:] { didSet { onPicturesChanged() } }
  var onPicturesChanged: () -> Void = {}

  /// The windows that pictures of the screen may show.
  var inPictures: [CGWindowID] {
    panels.values.filter { !$0.isHiddenFromPictures }.map { CGWindowID($0.windowNumber) }
  }

  init(messenger: FlutterBinaryMessenger, views: WindowViews) {
    channel = FlutterMethodChannel(name: "apollo/floating-windows", binaryMessenger: messenger)
    self.views = views
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let arguments = call.arguments as? [String: Any],
      let window = arguments["window"] as? String
    else { return result(Self.failed) }
    switch call.method {
    case "open": Task { result(await open(window, Setup(arguments))) }
    case "close": Task { result(await close(window)) }
    default:
      guard let panel = panels[window] else { return result(Self.failed) }
      guard update(panel, call.method, arguments) else {
        return ApolloMethodNotImplemented(result)
      }
      result(nil)
    }
  }

  private func update(_ panel: FloatingPanel, _ name: String, _ arguments: [String: Any]) -> Bool {
    switch name {
    case "moveTo": DisplayPlace(arguments["center"]).map { move(panel, to: $0) }
    case "setClickable": ClickableShape(arguments["clickable"]).map(panel.setShape)
    case "setHiddenFromPictures":
      (arguments["hidden"] as? Bool).map { panel.isHiddenFromPictures = $0 }
      onPicturesChanged()
    case "setHasDialog": (arguments["hasDialog"] as? Bool).map(panel.setHasDialog)
    case "giveFeedback":
      NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    case "show": panel.show()
    case "hide": panel.hide()
    case "takeFocus": panel.takeFocus()
    default: return false
    }
    return true
  }

  private func open(_ window: String, _ setup: Setup?) async -> FlutterError? {
    guard let setup, panels[window] == nil else { return Self.failed }
    let panel = FloatingPanel(
      size: setup.size, order: setup.order, shape: setup.shape, mayTakeFocus: setup.mayTakeFocus)
    panel.isHiddenFromPictures = setup.isHiddenFromPictures
    panels[window] = panel
    panel.center()
    move(panel, to: setup.center)
    let isShown = await views.showView(for: window, in: panel)
    // Closed while it was opening. That also disposes of the panel.
    guard panels[window] === panel else { return Self.failed }
    guard isShown else {
      panels[window] = nil
      panel.dispose()
      return FlutterError(code: "unavailable", message: nil, details: nil)
    }
    // The catcher passes these on already.
    (panel.contentViewController as? FlutterViewController)?.mouseTrackingMode = .none
    panel.delegate = self
    if setup.reportsOutsideClicks {
      panel.onOutsideClick { [weak self] in
        self?.channel.invokeMethod("outsideClick", arguments: ["window": window])
      }
      panel.takeFiles { [weak self] drag in self?.report(drag, over: window) }
    }
    return nil
  }

  private func close(_ window: String) async -> FlutterError? {
    guard let panel = panels.removeValue(forKey: window) else { return Self.failed }
    panel.delegate = nil
    await views.removeView(for: window)
    panel.dispose()
    return nil
  }

  private func move(_ panel: FloatingPanel, to center: DisplayPlace) {
    guard let screen = NSScreen.named(center.display) else { return }
    panel.move(to: center.origin(ofWindow: panel.frame.size, onDisplay: screen.frame))
  }

  private func report(_ drag: FileDrag, over window: String) {
    switch drag {
    case .moved(let place):
      channel.invokeMethod("fileDrag", arguments: ["window": window, "x": place.x, "y": place.y])
    case .left:
      channel.invokeMethod("fileDrag", arguments: ["window": window])
    case .dropped(let place, let files):
      Task {
        let files = await files.all().map(\.encoded)
        channel.invokeMethod(
          "fileDrag",
          arguments: ["window": window, "x": place.x, "y": place.y, "files": files])
      }
    }
  }

  func windowDidBecomeKey(_ notification: Notification) { focusChanged(notification, true) }
  func windowDidResignKey(_ notification: Notification) { focusChanged(notification, false) }

  private func focusChanged(_ notification: Notification, _ isFocused: Bool) {
    guard let window = panels.first(where: { $0.value === notification.object as? NSWindow })?.key
    else { return }
    channel.invokeMethod("focus", arguments: ["window": window, "focused": isFocused])
  }

  private static var failed: FlutterError {
    FlutterError(code: "failed", message: nil, details: nil)
  }

  private struct Setup {
    let order: Int
    let size: CGSize
    let center: DisplayPlace
    let shape: ClickableShape
    let mayTakeFocus: Bool
    let reportsOutsideClicks: Bool
    let isHiddenFromPictures: Bool

    init?(_ arguments: [String: Any]) {
      guard let order = arguments["order"] as? Int,
        let width = arguments["width"] as? Double,
        let height = arguments["height"] as? Double,
        let center = DisplayPlace(arguments["center"]),
        let shape = ClickableShape(arguments["clickable"]),
        let mayTakeFocus = arguments["mayTakeFocus"] as? Bool,
        let reportsOutsideClicks = arguments["reportsOutsideClicks"] as? Bool,
        let isHiddenFromPictures = arguments["hiddenFromPictures"] as? Bool
      else { return nil }
      self.order = order
      size = CGSize(width: width, height: height)
      self.center = center
      self.shape = shape
      self.mayTakeFocus = mayTakeFocus
      self.reportsOutsideClicks = reportsOutsideClicks
      self.isHiddenFromPictures = isHiddenFromPictures
    }
  }
}
