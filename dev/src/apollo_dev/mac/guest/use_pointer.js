// Runs inside the VM. Moves the pointer, clicks, or drags from one point to another.
//   move <x> <y> <to x> <to y>
//   click <x> <y> <left|right> <times>
//   drag <x> <y> <to x> <to y> <seconds> [seconds of rest before it lets go]
//   snap <x> <y> <to x> <to y> <seconds> <app whose window snaps into place>
ObjC.import('AppKit');
ObjC.import('CoreGraphics');
ObjC.bindFunction('CGPreflightPostEventAccess', ['bool', []]);

const PAUSE_SECONDS = 0.05;
// macOS drops an event, such as the release, if this process ends right after it.
const LAST_PAUSE_SECONDS = 0.25;
const STEP_SECONDS = 1 / 60;
const BUTTONS = {
  left: { number: 0, down: 1, up: 2 },
  right: { number: 1, down: 3, up: 4 },
};
const MOVE_STEPS = 20;
const MOVED = 5;
const LEFT_DRAGGED = 6;
const CLICK_COUNT_FIELD = 1;
const DELTA_X_FIELD = 4;
const DELTA_Y_FIELD = 5;

function post(type, point, button, fields = {}) {
  const source = $.CGEventSourceCreate($.kCGEventSourceStateHIDSystemState);
  const position = $.CGPointMake(point.x, point.y);
  const event = $.CGEventCreateMouseEvent(source, type, position, button);
  // A shortcut pressed before would otherwise still count as held.
  $.CGEventSetFlags(event, 0);
  for (const [field, value] of Object.entries(fields)) {
    $.CGEventSetIntegerValueField(event, Number(field), value);
  }
  $.CGEventPost($.kCGHIDEventTap, event);
}

function pointOnDisplay(x, y) {
  const { width, height } = $.CGDisplayBounds($.CGMainDisplayID()).size;
  const point = { x: Number(x), y: Number(y) };
  if (point.x < width && point.y < height) return point;
  throw new Error(`(${x}, ${y}) is outside the display of ${width}x${height} points`);
}

function move([fromX, fromY, toX, toY]) {
  const from = pointOnDisplay(fromX, fromY);
  const to = pointOnDisplay(toX, toY);
  for (let step = 0; step <= MOVE_STEPS; step++) {
    const progress = step / MOVE_STEPS;
    const point = {
      x: from.x + (to.x - from.x) * progress,
      y: from.y + (to.y - from.y) * progress,
    };
    post(MOVED, point, 0);
    delay(STEP_SECONDS);
  }
}

function click([x, y, buttonName, times]) {
  const point = pointOnDisplay(x, y);
  const button = BUTTONS[buttonName];
  post(MOVED, point, 0);
  delay(PAUSE_SECONDS);
  for (let count = 1; count <= Number(times); count++) {
    post(button.down, point, button.number, { [CLICK_COUNT_FIELD]: count });
    delay(PAUSE_SECONDS);
    post(button.up, point, button.number, { [CLICK_COUNT_FIELD]: count });
    delay(PAUSE_SECONDS);
  }
}

function snap([fromX, fromY, toX, toY, seconds, app]) {
  const target = pointOnDisplay(toX, toY);
  // Stop a little to one side. Only the X catching Pip can then put him in the middle.
  drag([fromX, fromY, target.x - 20, target.y, seconds], () => {
    const deadline = Date.now() + 5000;
    while (Date.now() < deadline) {
      const list = $.CGWindowListCopyWindowInfo($.kCGWindowListOptionOnScreenOnly, $.kCGNullWindowID);
      const windows = ObjC.deepUnwrap(ObjC.castRefToObject(list));
      if (windows.some((window) => {
        const frame = window.kCGWindowBounds;
        return window.kCGWindowOwnerName === app && window.kCGWindowLayer > 0 &&
          Math.abs(frame.X + frame.Width / 2 - target.x) <= 1 &&
          Math.abs(frame.Y + frame.Height / 2 - target.y) <= 1;
      })) return;
      delay(PAUSE_SECONDS);
    }
    throw new Error(`${app} did not snap to (${target.x}, ${target.y})`);
  });
}

function drag([fromX, fromY, toX, toY, seconds, rest = 0], hold = () => delay(Number(rest))) {
  const from = pointOnDisplay(fromX, fromY);
  const to = pointOnDisplay(toX, toY);
  const steps = Math.max(1, Math.round(Number(seconds) / STEP_SECONDS));
  const startedAt = Date.now();
  post(MOVED, from, 0);
  delay(PAUSE_SECONDS);
  post(BUTTONS.left.down, from, 0, { [CLICK_COUNT_FIELD]: 1 });
  delay(PAUSE_SECONDS);
  let last = from;
  for (let step = 1; step <= steps; step++) {
    const progress = step / steps;
    const point = {
      x: Math.round(from.x + (to.x - from.x) * progress),
      y: Math.round(from.y + (to.y - from.y) * progress),
    };
    post(LEFT_DRAGGED, point, 0, {
      [DELTA_X_FIELD]: point.x - last.x,
      [DELTA_Y_FIELD]: point.y - last.y,
    });
    last = point;
    const dueIn = startedAt / 1000 + PAUSE_SECONDS * 2 + step * STEP_SECONDS - Date.now() / 1000;
    if (dueIn > 0) delay(dueIn);
  }
  try {
    hold();
  } finally {
    post(BUTTONS.left.up, to, 0, { [CLICK_COUNT_FIELD]: 1 });
  }
}

function requireVm() {
  const app = Application.currentApplication();
  app.includeStandardAdditions = true;
  if (app.doShellScript('sysctl -n kern.hv_vmm_present') === '1') return;
  throw new Error('This only runs inside a VM.');
}

function run([action, ...options]) {
  requireVm();
  if (!$.CGPreflightPostEventAccess()) throw new Error('macOS does not allow input from here');
  try {
    ({ click, drag, move, snap })[action](options);
  } finally {
    delay(LAST_PAUSE_SECONDS);
  }
}
