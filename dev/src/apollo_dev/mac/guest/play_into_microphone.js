// Runs inside the VM. Plays a sound file once into the made-up microphone.
//   <file>
ObjC.import('AppKit');

const MICROPHONE = 'BlackHole2ch_UID';
const STEP_SECONDS = 0.05;

function requireVm() {
  const app = Application.currentApplication();
  app.includeStandardAdditions = true;
  if (app.doShellScript('sysctl -n kern.hv_vmm_present') === '1') return;
  throw new Error('This only runs inside a VM.');
}

function run([path]) {
  requireVm();
  const sound = $.NSSound.alloc.initWithContentsOfFileByReference(path, false);
  if (sound.isNil()) throw new Error('macOS cannot play this file.');
  sound.playbackDeviceIdentifier = MICROPHONE;
  if (!sound.play) throw new Error("There is no made-up microphone.");
  while (sound.isPlaying) {
    $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(STEP_SECONDS));
  }
}
