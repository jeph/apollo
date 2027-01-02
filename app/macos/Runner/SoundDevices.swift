import CoreAudio
import Foundation

/// The microphone and the speaker that macOS uses, by names that stay the same when a device comes
/// back.
struct SoundDevices: Equatable {
  private static let system = AudioObjectID(kAudioObjectSystemObject)
  private static let defaults = [
    kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDefaultOutputDevice,
  ]

  private let names: [String?]

  static var current: Self { Self(names: defaults.map(name)) }

  /// Calls [onChange] on [queue] for as long as the app runs, also when nothing really changed.
  static func listen(on queue: DispatchQueue, onChange: @escaping @Sendable () -> Void) {
    for selector in defaults {
      var address = address(of: selector)
      AudioObjectAddPropertyListenerBlock(system, &address, queue) { _, _ in onChange() }
    }
  }

  private static func name(of selector: AudioObjectPropertySelector) -> String? {
    var device = AudioObjectID(kAudioObjectUnknown)
    var name: Unmanaged<CFString>?
    guard read(selector, of: system, into: &device),
      read(kAudioDevicePropertyDeviceUID, of: device, into: &name)
    else { return nil }
    return name?.takeRetainedValue() as String?
  }

  private static func read<Value: BitwiseCopyable>(
    _ selector: AudioObjectPropertySelector, of object: AudioObjectID, into value: inout Value
  ) -> Bool {
    var address = address(of: selector)
    var size = UInt32(MemoryLayout<Value>.size)
    return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr
  }

  private static func address(
    of selector: AudioObjectPropertySelector
  ) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(
      mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
  }
}
