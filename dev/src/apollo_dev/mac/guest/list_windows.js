// Runs inside the VM. Prints the windows on the screen as JSON, the one in front first.
ObjC.import('AppKit');
ObjC.import('CoreGraphics');

function requireVm() {
  const app = Application.currentApplication();
  app.includeStandardAdditions = true;
  if (app.doShellScript('sysctl -n kern.hv_vmm_present') === '1') return;
  throw new Error('This only runs inside a VM.');
}

function run() {
  requireVm();
  const which =
    $.kCGWindowListOptionOnScreenOnly | $.kCGWindowListExcludeDesktopElements;
  const list = $.CGWindowListCopyWindowInfo(which, $.kCGNullWindowID);
  const windows = ObjC.deepUnwrap(ObjC.castRefToObject(list)).map((window) => ({
    id: window.kCGWindowNumber,
    app: window.kCGWindowOwnerName ?? '',
    pid: window.kCGWindowOwnerPID,
    title: window.kCGWindowName ?? '',
    layer: window.kCGWindowLayer,
    opacity: window.kCGWindowAlpha,
    x: window.kCGWindowBounds.X,
    y: window.kCGWindowBounds.Y,
    width: window.kCGWindowBounds.Width,
    height: window.kCGWindowBounds.Height,
  }));
  const front = $.NSWorkspace.sharedWorkspace.frontmostApplication;
  const frontApp = front.isNil() ? null : ObjC.unwrap(front.localizedName);
  return JSON.stringify({ front_app: frontApp, windows });
}
