// Runs inside the VM.
//   is-used        prints whether any app records from any microphone
//   choose <uid>   makes this one the Mac's microphone
import CoreAudio
import Foundation

let system = AudioObjectID(kAudioObjectSystemObject)

func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
  AudioObjectPropertyAddress(
    mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
    mElement: kAudioObjectPropertyElementMain)
}

func require(_ status: OSStatus, _ what: String) {
  guard status == noErr else { fatalError("macOS refused \(what) (\(status))") }
}

func recordingProcesses() -> Int {
  var list = address(kAudioHardwarePropertyProcessObjectList)
  var size: UInt32 = 0
  require(AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size), "its list of apps")
  var processes = [AudioObjectID](
    repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
  require(AudioObjectGetPropertyData(system, &list, 0, nil, &size, &processes), "its list of apps")
  return processes.filter { process in
    var records = address(kAudioProcessPropertyIsRunningInput)
    var answer: UInt32 = 0
    var length = UInt32(MemoryLayout<UInt32>.size)
    // An app that has just quit no longer answers.
    return AudioObjectGetPropertyData(process, &records, 0, nil, &length, &answer) == noErr
      && answer != 0
  }.count
}

func choose(_ uid: String) {
  var wanted = uid as CFString
  var device = AudioObjectID(0)
  var length = UInt32(MemoryLayout<AudioObjectID>.size)
  var find = address(kAudioHardwarePropertyTranslateUIDToDevice)
  require(
    AudioObjectGetPropertyData(
      system, &find, UInt32(MemoryLayout<CFString>.size), &wanted, &length, &device),
    "to look for \(uid)")
  guard device != 0 else { fatalError("There is no microphone \(uid). Run 'mac sound' first.") }
  var chosen = address(kAudioHardwarePropertyDefaultInputDevice)
  require(AudioObjectSetPropertyData(system, &chosen, 0, nil, length, &device), uid)
}

var isVm: Int32 = 0
var isVmSize = MemoryLayout<Int32>.size
sysctlbyname("kern.hv_vmm_present", &isVm, &isVmSize, nil, 0)
guard isVm == 1 else { fatalError("This only runs inside a VM.") }

let options = CommandLine.arguments.dropFirst()
if options.first == "choose", let uid = options.last {
  choose(uid)
} else {
  print(recordingProcesses() > 0)
}
