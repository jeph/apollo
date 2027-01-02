import Cocoa
import FlutterMacOS

@MainActor
final class StatusIcon: NSObject, NSMenuDelegate {
  private let channel: FlutterMethodChannel
  private var item: NSStatusItem?
  private var entries: [[String: String]] = []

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
        let label = arguments["label"] as? String,
        let description = arguments["description"] as? String,
        let entries = arguments["menu"] as? [[String: String]]
      else {
        result(FlutterError(code: "invalid_menu", message: "Invalid menu", details: nil))
        return
      }
      self.entries = entries
      show(label: label, description: description)
      result(nil)
    case "hide":
      if let item { NSStatusBar.system.removeStatusItem(item) }
      item = nil
      result(nil)
    default:
      ApolloMethodNotImplemented(result)
    }
  }

  private func show(label: String, description: String) {
    let item = self.item ?? makeItem()
    self.item = item
    item.length = label.isEmpty ? NSStatusItem.squareLength : NSStatusItem.variableLength
    guard let button = item.button else { return }
    button.title = label
    button.imagePosition = label.isEmpty ? .imageOnly : .imageLeading
    button.toolTip = description
    button.setAccessibilityLabel(description)
  }

  private func makeItem() -> NSStatusItem {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(resource: .statusIcon)
    let menu = NSMenu()
    menu.delegate = self
    item.menu = menu
    return item
  }

  // An open menu stays as it is, so that no entry moves away from the pointer.
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.items = entries.map { entry in
      guard let title = entry["title"] else { return .separator() }
      let id = entry["id"]
      let item = NSMenuItem(
        title: title, action: id == nil ? nil : #selector(choose), keyEquivalent: "")
      item.target = self
      item.representedObject = id
      return item
    }
  }

  @objc private func choose(_ entry: NSMenuItem) {
    channel.invokeMethod("chosen", arguments: entry.representedObject)
  }
}
