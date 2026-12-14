import AppKit
import IOKit.hidsystem

extension NSEvent {
  // Flutter tracks left and right Command separately. Dictation apps can send only .command.
  var resolvingPasteCommandKey: NSEvent {
    let flags = modifierFlags
    guard type == .keyDown,
      flags.intersection([.command, .option, .control, .shift]) == .command,
      flags.rawValue & UInt(NX_DEVICELCMDKEYMASK | NX_DEVICERCMDKEYMASK) == 0,
      charactersIgnoringModifiers?.lowercased() == "v",
      let paste = cgEvent?.copy()
    else { return self }
    paste.flags.insert(CGEventFlags(rawValue: UInt64(NX_DEVICELCMDKEYMASK)))
    return NSEvent(cgEvent: paste) ?? self
  }
}
