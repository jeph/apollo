#!/usr/bin/env bash
# Runs inside the VM. Plays a tone into a made-up sound device, or stops it. It ends by
# itself after ten minutes, in case nobody stops it.
#   start <device> | stop
set -euo pipefail
[[ $(sysctl -n kern.hv_vmm_present) == 1 ]] || { echo "This only runs inside a VM." >&2 && exit 1; }

mark=apollo-dev-hum
pkill -f "$mark" || true
[[ $1 == start ]] || exit 0

tone=$(mktemp -d)/tone.wav
/usr/bin/python3 - "$tone" << 'PYTHON'
import array, math, sys, wave

RATE = 48000
with wave.open(sys.argv[1], "wb") as file:
    file.setparams((1, 2, RATE, 0, "NONE", ""))
    wave_form = (int(8000 * math.sin(math.tau * 440 * i / RATE)) for i in range(RATE))
    file.writeframes(array.array("h", wave_form).tobytes())
PYTHON

read -r -d '' script << 'JAVASCRIPT' || true
ObjC.import('AppKit');
function run([mark, path, device, seconds]) {
  const sound = $.NSSound.alloc.initWithContentsOfFileByReference(path, false);
  sound.playbackDeviceIdentifier = device;
  sound.loops = true;
  if (!sound.play) throw new Error(`Nothing plays on ${device}.`);
  const end = $.NSDate.dateWithTimeIntervalSinceNow(Number(seconds));
  $.NSRunLoop.currentRunLoop.runUntilDate(end);
}
JAVASCRIPT
nohup osascript -l JavaScript -e "$script" "$mark" "$tone" "$2" 600 > /dev/null 2>&1 &
sleep 1
pgrep -f "$mark" > /dev/null || {
  echo "macOS cannot play the tone." >&2
  exit 1
}
