// Runs inside the VM. Presses a key, or several with commas between them, while holding
// modifiers. Then it lets go of all of them.
ObjC.import('CoreGraphics');
ObjC.bindFunction('CGPreflightPostEventAccess', ['bool', []]);

// Each flag also names the left key itself. Flutter looks only at that part.
const MODIFIERS = {
  cmd: { code: 55, flag: 0x100008 },
  shift: { code: 56, flag: 0x20002 },
  alt: { code: 58, flag: 0x80020 },
  ctrl: { code: 59, flag: 0x40001 },
  fn: { code: 63, flag: 0x800000 },
};
const PAUSE_SECONDS = 0.03;
// macOS drops an event whose sender is gone too soon.
const LAST_PAUSE_SECONDS = 0.2;

function requireVm() {
  const app = Application.currentApplication();
  app.includeStandardAdditions = true;
  if (app.doShellScript('sysctl -n kern.hv_vmm_present') === '1') return;
  throw new Error('This only runs inside a VM.');
}

function run([keyCodes, ...names]) {
  requireVm();
  if (!$.CGPreflightPostEventAccess()) throw new Error('macOS does not allow input from here');

  const source = $.CGEventSourceCreate($.kCGEventSourceStateHIDSystemState);
  const held = [];
  const post = (code, isDown) => {
    const event = $.CGEventCreateKeyboardEvent(source, code, isDown);
    const flags = held.reduce((sum, modifier) => sum | modifier.flag, 0);
    const isModifier = Object.values(MODIFIERS).some((modifier) => modifier.code === code);
    // Arrow and function keys carry flags of their own.
    const ownFlags = isModifier ? 0 : Number($.CGEventGetFlags(event)) & 0xa00000;
    $.CGEventSetFlags(event, flags | ownFlags);
    $.CGEventPost($.kCGHIDEventTap, event);
    delay(PAUSE_SECONDS);
  };

  for (const name of names) {
    held.push(MODIFIERS[name]);
    post(MODIFIERS[name].code, true);
  }
  for (const keyCode of keyCodes.split(',').map(Number)) {
    post(keyCode, true);
    post(keyCode, false);
  }
  while (held.length > 0) post(held.pop().code, false);
  delay(LAST_PAUSE_SECONDS);
}
