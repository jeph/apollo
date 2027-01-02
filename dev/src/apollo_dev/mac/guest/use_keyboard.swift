// Runs inside the VM.
//   layout <input source>   Chooses a keyboard layout, such as com.apple.keylayout.German
//   held                    Prints as JSON which buttons and modifier keys macOS takes for pressed
//   release                 Lets go of them
import Carbon.HIToolbox
import CoreGraphics
import Foundation

let buttons: [(name: String, button: CGMouseButton, up: CGEventType)] = [
  ("left button", .left, .leftMouseUp),
  ("right button", .right, .rightMouseUp),
  ("middle button", .center, .otherMouseUp),
]
let modifiers: [(name: String, keys: [Int])] = [
  ("cmd", [kVK_Command, kVK_RightCommand]),
  ("shift", [kVK_Shift, kVK_RightShift]),
  ("alt", [kVK_Option, kVK_RightOption]),
  ("ctrl", [kVK_Control, kVK_RightControl]),
  ("fn", [kVK_Function]),
]

func isHeld(_ button: CGMouseButton) -> Bool {
  CGEventSource.buttonState(.combinedSessionState, button: button)
}

func isHeld(_ key: Int) -> Bool {
  CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(key))
}

func printHeld() throws {
  let names =
    buttons.filter { isHeld($0.button) }.map(\.name)
    + modifiers.filter { $0.keys.contains(where: isHeld) }.map(\.name)
  print(String(decoding: try JSONEncoder().encode(names), as: UTF8.self))
}

func release() {
  for (_, button, up) in buttons where isHeld(button) {
    CGEvent(
      mouseEventSource: nil, mouseType: up,
      mouseCursorPosition: CGEvent(source: nil)?.location ?? .zero, mouseButton: button
    )?.post(tap: .cghidEventTap)
  }
  for key in modifiers.flatMap(\.keys) where isHeld(key) {
    let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: false)
    event?.flags = []
    event?.post(tap: .cghidEventTap)
  }
  // macOS drops an event whose sender is gone too soon.
  usleep(200_000)
}

func choose(_ id: String) {
  let wanted = [kTISPropertyInputSourceID: id] as CFDictionary
  let found = TISCreateInputSourceList(wanted, true)?.takeRetainedValue() as? [TISInputSource]
  guard let source = found?.first else { fatalError("There is no input source \(id)") }
  TISEnableInputSource(source)
  guard TISSelectInputSource(source) == noErr else { fatalError("macOS refuses \(id)") }
}

var isVm: Int32 = 0
var isVmSize = MemoryLayout<Int32>.size
sysctlbyname("kern.hv_vmm_present", &isVm, &isVmSize, nil, 0)
guard isVm == 1 else { fatalError("This only runs inside a VM.") }

switch CommandLine.arguments[1] {
case "layout": choose(CommandLine.arguments[2])
case "held": try printHeld()
case "release": release()
default: fatalError("Unknown action")
}
