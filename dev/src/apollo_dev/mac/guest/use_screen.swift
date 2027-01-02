// Runs inside the VM.
//   work-area                   Prints the part of the screen free of the menu bar and Dock
//   fill <bundle identifier>    Makes the front window of an app as large as it can be
//   cover                       Hides everything behind a window that lets clicks through
//   resize                      Gives the display another size
//   watch <bundle identifier>   Notes which windows of an app are on the screen, and since when
//   watched                     Prints these notes as JSON, one line for each change
//   undo                        Ends cover, resize and watch
// What goes on afterwards ends by itself after ten minutes, in case nobody ends it.
import AppKit
import ApplicationServices

struct Frame: Encodable, Equatable {
  let left: Double
  let top: Double
  let width: Double
  let height: Double
}

struct Change: Encodable {
  enum CodingKeys: String, CodingKey {
    case timestamp = "at"
    case frames
  }

  let timestamp: Int
  let frames: [Frame]
}

let notes = URL(filePath: "/tmp/apollo-dev-windows.jsonl")
let longest = 600.0
let stay = "stay"

func fail(_ problem: String) -> Never {
  FileHandle.standardError.write(Data("\(problem)\n".utf8))
  exit(1)
}

func app(_ bundleIdentifier: String) -> NSRunningApplication? {
  NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first
}

/// Starts this program again, which then goes on after this one has ended.
func stayOn(_ arguments: [String]) throws {
  let process = Process()
  process.executableURL = URL(filePath: CommandLine.arguments[0])
  process.arguments = [stay] + arguments
  process.standardInput = FileHandle.nullDevice
  process.standardOutput = FileHandle.nullDevice
  process.standardError = FileHandle.nullDevice
  try process.run()
  sleep(1)
  guard process.isRunning else { fail("macOS refuses to \(arguments[0])") }
}

func undo() throws {
  let process = Process()
  process.executableURL = URL(filePath: "/usr/bin/pkill")
  process.arguments = ["-f", "use_screen \(stay)"]
  try process.run()
  process.waitUntilExit()
}

@MainActor
func workArea() -> CGRect {
  guard let screen = NSScreen.screens.first else { fail("No display") }
  var free = screen.visibleFrame
  free.origin.y = screen.frame.maxY - free.maxY
  return free
}

@MainActor
func fill(_ bundleIdentifier: String) {
  guard let app = app(bundleIdentifier) else {
    fail("\(bundleIdentifier) is not open")
  }
  let root = AXUIElementCreateApplication(app.processIdentifier)
  var windows: AnyObject?
  AXUIElementCopyAttributeValue(root, kAXWindowsAttribute as CFString, &windows)
  guard let window = (windows as? [AXUIElement])?.first else {
    fail("\(bundleIdentifier) has no window")
  }
  let free = workArea()
  var origin = free.origin
  var size = free.size
  for (name, value) in [
    (kAXPositionAttribute, AXValueCreate(.cgPoint, &origin)),
    (kAXSizeAttribute, AXValueCreate(.cgSize, &size)),
  ] {
    guard let value else { continue }
    AXUIElementSetAttributeValue(window, name as CFString, value)
  }
}

@MainActor
func cover() {
  guard let screen = NSScreen.screens.first else { fail("There is no display") }
  NSApplication.shared.setActivationPolicy(.accessory)
  let window = NSWindow(
    contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
  window.level = .screenSaver
  window.backgroundColor = .darkGray
  window.ignoresMouseEvents = true
  window.orderFrontRegardless()
  NSApp.run()
}

/// macOS takes the old size back when this program ends.
func resize() {
  let display = CGMainDisplayID()
  let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
  let modes = CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode] ?? []
  guard let now = CGDisplayCopyDisplayMode(display) else { exit(1) }
  // As sharp as before, because a screenshot has two pixels per point then too.
  let other = modes.first {
    $0.isUsableForDesktopGUI() && $0.width >= 800 && $0.width != now.width
      && $0.pixelWidth * now.width == now.pixelWidth * $0.width
  }
  guard let other, CGDisplaySetDisplayMode(display, other, nil) == .success else { exit(1) }
  sleep(UInt32(longest))
}

func frames(of process: pid_t) -> [Frame] {
  let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
  let windows = list as? [[CFString: Any]] ?? []
  return windows.compactMap { window in
    guard window[kCGWindowOwnerPID] as? pid_t == process,
      let bounds = window[kCGWindowBounds] as? NSDictionary,
      let frame = CGRect(dictionaryRepresentation: bounds)
    else { return nil }
    return Frame(
      left: frame.minX, top: frame.minY, width: frame.width, height: frame.height)
  }
}

func watch(_ bundleIdentifier: String) throws {
  guard let process = app(bundleIdentifier)?.processIdentifier else { exit(1) }
  try Data().write(to: notes)
  let file = try FileHandle(forWritingTo: notes)
  var last: [Frame]?
  let end = Date.now + longest
  while .now < end {
    let now = frames(of: process)
    if now != last {
      let change = Change(timestamp: Int(Date.now.timeIntervalSince1970 * 1000), frames: now)
      try file.write(contentsOf: JSONEncoder().encode(change) + Data("\n".utf8))
      last = now
    }
    usleep(20_000)
  }
}

var isVm: Int32 = 0
var isVmSize = MemoryLayout<Int32>.size
sysctlbyname("kern.hv_vmm_present", &isVm, &isVmSize, nil, 0)
guard isVm == 1 else { fail("This only runs inside a VM.") }

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "work-area":
  let area = workArea()
  let frame = Frame(left: area.minX, top: area.minY, width: area.width, height: area.height)
  try FileHandle.standardOutput.write(contentsOf: JSONEncoder().encode(frame))
case "fill": fill(arguments[1])
case "cover", "resize", "watch": try stayOn(arguments)
case "watched": print(try String(contentsOf: notes, encoding: .utf8), terminator: "")
case "undo": try undo()
case stay:
  signal(SIGHUP, SIG_IGN)
  switch arguments[1] {
  case "cover":
    Timer.scheduledTimer(withTimeInterval: longest, repeats: false) { _ in exit(0) }
    cover()
  case "resize": resize()
  default: try watch(arguments[2])
  }
default: fail("Unknown action")
}
