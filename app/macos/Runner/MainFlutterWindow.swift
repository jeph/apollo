import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    contentViewController = flutterViewController
    contentMinSize = NSSize(width: 420, height: 480)
    let visible = screen?.visibleFrame.size ?? frame.size
    setContentSize(NSSize(width: min(1180, visible.width), height: min(780, visible.height - 48)))
    center()
    setFrameAutosaveName("Apollo")

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
