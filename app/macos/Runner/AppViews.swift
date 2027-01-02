import Cocoa
import FlutterMacOS

@MainActor
final class AppViews: NSObject {
  private let engine: MainWindowEngine
  private let channel: FlutterMethodChannel
  private var controllers: [String: FlutterViewController] = [:]

  init(engine: MainWindowEngine) {
    self.engine = engine
    channel = FlutterMethodChannel(name: "apollo/windows", binaryMessenger: engine.binaryMessenger)
    super.init()
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(windowDidBecomeKey),
      name: NSWindow.didBecomeKeyNotification,
      object: nil
    )
  }

  // True after the first picture. False when the view was removed before that, or when this version
  // of Flutter can't show a second window. The name is one of Dart's `AppWindow`.
  func showView(for window: String, in panel: NSWindow) async -> Bool {
    guard controllers[window] == nil, engine.allowMoreViews() else { return false }
    let controller = FlutterViewController(engine: engine, nibName: nil, bundle: nil)
    controller.backgroundColor = .clear
    controllers[window] = controller
    let frame = panel.frame
    panel.contentViewController = controller
    panel.setFrame(frame, display: false)
    let arguments: [String: Any] = [
      "window": window, "view": controller.viewIdentifier,
    ]
    let isShown = await tellFlutter("open", arguments)
    guard controllers[window] === controller else { return false }
    if !isShown { await removeView(for: window) }
    return isShown
  }

  // Call this while the panel still has the view.
  func removeView(for window: String) async {
    guard controllers.removeValue(forKey: window) != nil else { return }
    _ = await tellFlutter("close", window)
  }

  func owner(
    ofSemantics update: UnsafeRawPointer,
    main: FlutterViewController
  ) -> FlutterViewController? {
    guard engine.allowsMoreViews else { return main }
    let identifier = FlutterWindowSupport.viewIdentifier(ofSemantics: update)
    guard identifier != main.viewIdentifier else { return main }
    return controllers.values.first { $0.viewIdentifier == identifier }
  }

  // Without this, Flutter keeps typing into the window that had the keyboard before, also after
  // that one is closed.
  @objc private func windowDidBecomeKey(_ notification: Notification) {
    guard engine.allowsMoreViews,
      let window = notification.object as? NSWindow,
      let controller = window.contentViewController as? FlutterViewController,
      controller.engine === engine
    else { return }
    channel.invokeMethod("focus", arguments: controller.viewIdentifier)
  }

  private func tellFlutter(_ method: String, _ arguments: Any) async -> Bool {
    await withCheckedContinuation { told in
      channel.invokeMethod(method, arguments: arguments) { told.resume(returning: $0 == nil) }
    }
  }
}

// The Mac hands over what VoiceOver reads in any window as if it were Apollo's own.
final class MainViewController: FlutterViewController {
  var views: AppViews?

  private typealias UpdateSemantics = @convention(c) (AnyObject, Selector, UnsafeRawPointer) -> Void

  @objc(updateSemantics:)
  func routeSemantics(_ update: UnsafeRawPointer) {
    let selector = FlutterWindowSupport.updateSemantics
    guard let views, let owner = views.owner(ofSemantics: update, main: self),
      let method = class_getMethodImplementation(FlutterViewController.self, selector)
    else { return }
    unsafeBitCast(method, to: UpdateSemantics.self)(owner, selector, update)
  }
}
