import Cocoa
import FlutterMacOS
import Foundation
import IOKit.hidsystem

class MainFlutterWindow: NSWindow {
  private var updates: MacUpdates?

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    // Flutter tracks left and right Command separately. Dictation apps can send only .command.
    let flags = event.modifierFlags
    guard event.type == .keyDown,
          flags.intersection([.command, .option, .control, .shift]) == .command,
          flags.rawValue & UInt(NX_DEVICELCMDKEYMASK | NX_DEVICERCMDKEYMASK) == 0,
          event.charactersIgnoringModifiers?.lowercased() == "v",
          let paste = event.cgEvent?.copy() else {
      return super.performKeyEquivalent(with: event)
    }
    paste.flags.insert(CGEventFlags(rawValue: UInt64(NX_DEVICELCMDKEYMASK)))
    return super.performKeyEquivalent(with: NSEvent(cgEvent: paste) ?? event)
  }

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    contentViewController = flutterViewController
    contentMinSize = NSSize(width: 420, height: 480)
    let visible = screen?.visibleFrame.size ?? frame.size
    setContentSize(NSSize(width: min(1180, visible.width), height: min(780, visible.height - 48)))
    center()
    setFrameAutosaveName("Apollo")

    RegisterGeneratedPlugins(registry: flutterViewController)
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
        result(FlutterMethodNotImplemented)
        return
      }
      guard let style = call.arguments as? [String: Any],
            let background = style["background"] as? Int,
            let dark = style["dark"] as? Bool else {
        result(FlutterError(code: "invalid_style", message: "Invalid title bar style", details: nil))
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

    super.awakeFromNib()
  }
}
