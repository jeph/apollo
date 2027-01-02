// Runs inside the VM. Prints what an app shows to assistive technology as JSON, its window
// in front first, and the size of the display.
//   <bundle identifier> [menu-bar]
// With `menu-bar` it reads the app's icon in the menu bar instead, and its open menu.
import AppKit
import ApplicationServices

struct Element: Encodable {
  let labels: [String]
  let x: Int
  let y: Int
}

struct Shown: Encodable {
  let width: Int
  let height: Int
  let elements: [Element]
}

let names = [
  kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXHelpAttribute,
  kAXPlaceholderValueAttribute,
]
let deepest = 60

func value(_ name: String, of element: AXUIElement) -> AnyObject? {
  var value: AnyObject?
  AXUIElementCopyAttributeValue(element, name as CFString, &value)
  return value
}

func frame(of element: AXUIElement) -> CGRect? {
  guard let position = value(kAXPositionAttribute, of: element),
    let size = value(kAXSizeAttribute, of: element),
    CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
  else { return nil }
  var frame = CGRect.zero
  AXValueGetValue(unsafeDowncast(position, to: AXValue.self), .cgPoint, &frame.origin)
  AXValueGetValue(unsafeDowncast(size, to: AXValue.self), .cgSize, &frame.size)
  return frame
}

func read(
  _ element: AXUIElement, depth: Int, seen: inout Set<AXUIElement>, into found: inout [Element]
) {
  guard depth < deepest, seen.insert(element).inserted else { return }
  if value(kAXRoleAttribute, of: element) as? String == kAXMenuBarRole { return }
  let texts = names.compactMap { value($0, of: element) as? String }.filter { !$0.isEmpty }
  if !texts.isEmpty, let frame = frame(of: element), !frame.isEmpty {
    let labels = NSOrderedSet(array: texts).array as? [String] ?? texts
    found.append(Element(labels: labels, x: Int(frame.midX), y: Int(frame.midY)))
  }
  for child in value(kAXChildrenAttribute, of: element) as? [AXUIElement] ?? [] {
    read(child, depth: depth + 1, seen: &seen, into: &found)
  }
}

var isVm: Int32 = 0
var isVmSize = MemoryLayout<Int32>.size
sysctlbyname("kern.hv_vmm_present", &isVm, &isVmSize, nil, 0)
guard isVm == 1 else { fatalError("This only runs inside a VM.") }

guard AXIsProcessTrusted() else { fatalError("macOS does not let this read the screen") }
var found: [Element] = []
if let app = NSRunningApplication.runningApplications(
  withBundleIdentifier: CommandLine.arguments[1]
).first {
  let root = AXUIElementCreateApplication(app.processIdentifier)
  // Flutter describes its views only once something like a screen reader asks.
  AXUIElementSetAttributeValue(root, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
  var seen = Set<AXUIElement>()
  if CommandLine.arguments.last == "menu-bar" {
    let bar = value(kAXExtrasMenuBarAttribute, of: root)
    let icons = bar.flatMap {
      value(kAXChildrenAttribute, of: unsafeDowncast($0, to: AXUIElement.self))
    }
    for icon in icons as? [AXUIElement] ?? [] {
      read(icon, depth: 0, seen: &seen, into: &found)
    }
  } else {
    for window in value(kAXWindowsAttribute, of: root) as? [AXUIElement] ?? [] {
      read(window, depth: 0, seen: &seen, into: &found)
    }
    read(root, depth: 0, seen: &seen, into: &found)
  }
}
let display = CGDisplayBounds(CGMainDisplayID())
let shown = Shown(width: Int(display.width), height: Int(display.height), elements: found)
print(String(decoding: try JSONEncoder().encode(shown), as: UTF8.self))
