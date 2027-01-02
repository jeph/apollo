import Cocoa
import FlutterMacOS

@MainActor
final class StatusIcon: NSObject {
  private let channel: FlutterMethodChannel
  private var item: NSStatusItem?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "apollo/status-icon", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "show":
      guard let arguments = call.arguments as? [String: Any],
        let name = arguments["name"] as? String,
        let choices = arguments["choices"] as? [[String: String]]
      else {
        result(FlutterError(code: "invalid_menu", message: "Invalid menu", details: nil))
        return
      }
      show(name: name, choices: choices)
      result(nil)
    case "hide":
      if let item { NSStatusBar.system.removeStatusItem(item) }
      item = nil
      result(nil)
    default:
      ApolloMethodNotImplemented(result)
    }
  }

  private func show(name: String, choices: [[String: String]]) {
    guard item == nil else { return }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(resource: .statusIcon)
    item.button?.toolTip = name
    item.button?.setAccessibilityLabel(name)
    let menu = NSMenu()
    for choice in choices {
      let entry = NSMenuItem(
        title: choice["title"] ?? "", action: #selector(choose), keyEquivalent: "")
      entry.target = self
      entry.representedObject = choice["id"]
      menu.addItem(entry)
    }
    item.menu = menu
    self.item = item
  }

  @objc private func choose(_ entry: NSMenuItem) {
    channel.invokeMethod("chosen", arguments: entry.representedObject)
  }
}
