import Cocoa
import FlutterMacOS
import Foundation

class MainFlutterWindow: NSWindow {
  private var updates: MacUpdates?

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    super.performKeyEquivalent(with: event.resolvingPasteCommandKey)
  }

  override func awakeFromNib() {
    MainActor.assumeIsolated { configureWindow() }
    super.awakeFromNib()
  }

  private func configureWindow() {
    let flutterViewController = FlutterViewController()
    contentViewController = flutterViewController
    contentMinSize = NSSize(width: 420, height: 480)
    let visible = screen?.visibleFrame.size ?? frame.size
    setContentSize(NSSize(width: min(1180, visible.width), height: min(780, visible.height - 48)))
    center()
    setFrameAutosaveName("Apollo")

    RegisterGeneratedPlugins(registry: flutterViewController)
    VoiceWaveform.register(with: flutterViewController.engine.binaryMessenger)
    updates = MacUpdates(
      messenger: flutterViewController.engine.binaryMessenger,
      defaults: .standard,
      bundle: .main
    )
    titlebarAppearsTransparent = true
    titlebarSeparatorStyle = .none
    let channel = FlutterMethodChannel(
      name: "apollo/window",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "setTitleBar" else {
        ApolloMethodNotImplemented(result)
        return
      }
      guard let style = call.arguments as? [String: Any],
        let background = style["background"] as? Int,
        let dark = style["dark"] as? Bool
      else {
        result(
          FlutterError(code: "invalid_style", message: "Invalid title bar style", details: nil))
        return
      }
      self?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      self?.backgroundColor = NSColor(
        srgbRed: CGFloat((background >> 16) & 0xFF) / 255,
        green: CGFloat((background >> 8) & 0xFF) / 255,
        blue: CGFloat(background & 0xFF) / 255,
        alpha: 1
      )
      result(nil)
    }
  }
}
