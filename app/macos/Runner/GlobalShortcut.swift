import Carbon.HIToolbox
import FlutterMacOS

@MainActor
final class GlobalShortcut: NSObject {
  private let channel: FlutterMethodChannel
  private var hotKey: EventHotKeyRef?
  private var handler: EventHandlerRef?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "apollo/shortcut", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "claim":
      guard let arguments = call.arguments as? [String: Any],
        let keyCode = arguments["keyCode"] as? UInt32
      else {
        result(FlutterError(code: "invalid_keys", message: "Invalid shortcut", details: nil))
        return
      }
      let modifiers = [
        "control": controlKey, "option": optionKey, "shift": shiftKey, "command": cmdKey,
      ].filter { arguments[$0.key] as? Bool == true }.values.reduce(0, |)
      result(claim(keyCode: keyCode, modifiers: UInt32(modifiers)))
    case "release":
      release()
      result(nil)
    default:
      ApolloMethodNotImplemented(result)
    }
  }

  private func claim(keyCode: UInt32, modifiers: UInt32) -> Bool {
    release()
    guard listen(), !isUsedByMac(keyCode: keyCode, modifiers: modifiers) else { return false }
    let identifier = EventHotKeyID(signature: OSType(0x4150_4C4F), id: 1)
    return RegisterEventHotKey(
      keyCode, modifiers, identifier, GetApplicationEventTarget(),
      OptionBits(kEventHotKeyExclusive), &hotKey) == noErr
  }

  private func release() {
    if let hotKey { UnregisterEventHotKey(hotKey) }
    hotKey = nil
  }

  private func listen() -> Bool {
    guard handler == nil else { return true }
    var pressed = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    return InstallEventHandler(
      GetApplicationEventTarget(),
      { _, _, shortcut in
        guard let shortcut else { return OSStatus(eventNotHandledErr) }
        MainActor.assumeIsolated {
          Unmanaged<GlobalShortcut>.fromOpaque(shortcut).takeUnretainedValue().press()
        }
        return noErr
      }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr
  }

  private func press() {
    channel.invokeMethod("pressed", arguments: nil)
  }

  // macOS registers the shortcut anyway, but acts on its own one first.
  private func isUsedByMac(keyCode: UInt32, modifiers: UInt32) -> Bool {
    var list: Unmanaged<CFArray>?
    guard CopySymbolicHotKeys(&list) == noErr,
      let shortcuts = list?.takeRetainedValue() as? [[String: Any]]
    else { return false }
    // Arrows and function keys, which only macOS lists with fn.
    let ownModifiers = keyCode < kVK_F5 ? modifiers : modifiers | UInt32(kEventKeyModifierFnMask)
    return shortcuts.contains {
      $0[kHISymbolicHotKeyEnabled] as? Bool == true
        && $0[kHISymbolicHotKeyCode] as? UInt32 == keyCode
        && $0[kHISymbolicHotKeyModifiers] as? UInt32 == ownModifiers
    }
  }
}
