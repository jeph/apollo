import Cocoa
import FlutterMacOS

final class MainWindowEngine: FlutterEngine {
  private(set) var allowsMoreViews = false
  private var hidesFirstView = false

  // Flutter refuses to allow more views once it has one, though nothing depends on that order.
  override var viewController: FlutterViewController? {
    get { hidesFirstView ? nil : super.viewController }
    set { super.viewController = newValue }
  }

  func allowMoreViews() -> Bool {
    guard !allowsMoreViews else { return true }
    guard
      FlutterWindowSupport.isAvailable(
        engine: FlutterEngine.self, controller: FlutterViewController.self)
    else { return false }
    hidesFirstView = true
    perform(FlutterWindowSupport.enableMultiView)
    hidesFirstView = false
    allowsMoreViews = true
    return true
  }
}
