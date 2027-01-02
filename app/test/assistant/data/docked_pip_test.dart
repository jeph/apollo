@TestOn('mac-os || windows')
library;

import 'package:apollo/assistant/data/docked_pip.dart';
import 'package:apollo/assistant/data/drop_target.dart';
import 'package:apollo/assistant/data/pip.dart';
import 'package:apollo/assistant/data/pip_place_store.dart';
import 'package:apollo/assistant/data/pip_window.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/desktop_fakes.dart';

/// 70% of the way between the highest and the lowest place on the laptop.
const DisplayPlace _first = (display: 'laptop', point: (x: 1473, y: 639));
const _frame = Duration(milliseconds: 16);

void main() {
  late FakeFloatingWindows windows;
  late FakeDisplays displays;
  late Pip pip;
  late DropTarget target;
  late int taps;
  late int drops;

  DockedPip build() {
    final docked = DockedPip(
      displays: displays,
      window: PipWindow(windows: windows, displays: displays, pip: pip),
      pip: pip,
      target: target,
      store: PipPlaceStore(SharedPreferencesAsync()),
      onTap: () => taps++,
      onDropped: () => drops++,
    );
    return docked;
  }

  late DockedPip docked;

  /// A future from outside the time of a widget test would never come in it.
  void testPip(String description, WidgetTesterCallback test) =>
      testWidgets(description, (tester) async {
        SharedPreferencesAsyncPlatform.instance =
            InMemorySharedPreferencesAsync.empty();
        windows = FakeFloatingWindows();
        displays = FakeDisplays();
        pip = Pip();
        target = DropTarget(windows);
        taps = 0;
        drops = 0;
        docked = build();
        addTearDown(pip.close);
        await test(tester);
        docked
          ..isAnimated = false
          ..hide();
        await tester.pump();
      }, timeout: const Timeout(Duration(seconds: 30)));

  Iterable<FakeFloatingWindow> shown(AppWindow window) => windows.opened.where(
    (open) => open.setup.window == window && open.isShown,
  );
  DisplayPlace place() => shown(AppWindow.pip).single.center;

  Future<void> land(WidgetTester tester) async {
    for (var i = 0; i < 400; i++) {
      await tester.pump(_frame);
    }
  }

  const middle = Offset(1, 1);
  Offset inWindow(Offset way) => middle * Pip.reach + way;
  var clock = Duration.zero;

  void press({int buttons = kPrimaryButton}) => docked.onPointer(
    PointerDownEvent(
      kind: .mouse,
      buttons: buttons,
      position: inWindow(Offset.zero),
      timeStamp: clock += _frame,
    ),
  );

  void drag(Offset way) => docked.onPointer(
    PointerMoveEvent(
      kind: .mouse,
      position: inWindow(way),
      timeStamp: clock += _frame,
    ),
  );

  void release(Offset way) => docked.onPointer(
    PointerUpEvent(
      kind: .mouse,
      position: inWindow(way),
      timeStamp: clock += _frame,
    ),
  );

  testPip('should wait at the right edge and look to the middle', (
    tester,
  ) async {
    await docked.show();

    expect(place(), _first);
    expect(docked.seat.value, (center: _first, edge: PipEdge.right));
  });

  testPip('should tell a click from a drag', (tester) async {
    await docked.show();

    press();
    drag(const Offset(2, 1));
    release(const Offset(2, 1));

    expect((taps, place()), (1, _first));
  });

  testPip('should leave the other buttons of the mouse alone', (tester) async {
    await docked.show();

    press(buttons: kSecondaryButton);
    drag(const Offset(-300, 0));
    release(const Offset(-300, 0));

    expect((taps, place()), (0, _first));
  });

  testPip('should follow the mouse, land at the nearest edge and stay '
      'there after a restart', (tester) async {
    await docked.show();

    press();
    drag(const Offset(-1000, -100));
    expect(place(), (display: 'laptop', point: (x: 473.0, y: 539.0)));
    expect(docked.seat.value, isNull);
    // The mouse has stopped, so nothing carries him on.
    clock += const Duration(seconds: 1);
    drag(const Offset(-1000, -100));
    release(const Offset(-1000, -100));
    await land(tester);

    const there = (display: 'laptop', point: (x: 27.0, y: 539.0));
    expect(docked.seat.value, (center: there, edge: PipEdge.left));
    expect((taps, place()), (0, there));

    docked = build();
    await docked.show();
    expect(shown(AppWindow.pip).last.center, there);
  });

  testPip('should cross the display when he is flicked', (tester) async {
    await docked.show();

    press();
    for (final way in [-20.0, -50.0, -90.0, -130.0]) {
      drag(Offset(way, 0));
    }
    release(const Offset(-130, 0));
    await land(tester);

    expect(docked.seat.value?.edge, PipEdge.left);
  });

  testPip('should be caught in the air', (tester) async {
    await docked.show();
    press();
    for (final way in [-20.0, -50.0, -90.0, -130.0]) {
      drag(Offset(way, 0));
    }
    release(const Offset(-130, 0));
    for (var i = 0; i < 12; i++) {
      await tester.pump(_frame);
    }

    press();
    final caught = place();
    await tester.pump(_frame);

    expect(caught.point.x, inExclusiveRange(200, 1300));
    expect(place(), caught);
  });

  testPip('should go to the display under the mouse and come back to it '
      'when it is plugged in again', (tester) async {
    await docked.show();

    press();
    drag(const Offset(300, 0));
    drag(const Offset(320, 0));
    expect(place(), (display: 'monitor', point: (x: 293.0, y: 639.0)));
    clock += const Duration(seconds: 1);
    drag(const Offset(320, 0));
    release(const Offset(320, 0));
    await land(tester);
    const there = (display: 'monitor', point: (x: 27.0, y: 639.0));
    expect(place(), there);

    final both = displays.current;
    displays.change(DisplayLayout([both.main]));
    expect(place().display, 'laptop');
    displays.change(both);
    expect(place(), there);
  });

  testPip('should go on with a drag while another display changes', (
    tester,
  ) async {
    await docked.show();
    press();
    drag(const Offset(-400, 0));

    displays.change(DisplayLayout([displays.current.main]));
    drag(const Offset(-500, 0));

    expect(place().point.x, 973);
  });

  testPip('should go into the X that comes when the mouse is still', (
    tester,
  ) async {
    await docked.show();
    press();
    drag(const Offset(-100, 0));
    for (var i = 0; i < 20; i++) {
      await tester.pump(_frame);
    }
    expect(target.look.value.reveal, 1);
    final cross = shown(AppWindow.dropTarget).single;
    expect(cross.center, (
      display: 'laptop',
      point: (x: 750.0, y: 820.0 + (DropTarget.below - DropTarget.above) / 2),
    ));

    drag(const Offset(-715, 175));
    expect(target.look.value.isCaptured, isTrue);
    expect(place(), (display: 'laptop', point: (x: 750.0, y: 820.0)));
    expect(shown(AppWindow.pip).single.feedbacks, 1);
    release(const Offset(-715, 175));
    expect(drops, 0);
    await land(tester);

    expect(drops, 1);
    expect(windows.opened.every((window) => window.isClosed), isTrue);
    await docked.show();
    expect(place(), _first);
  });

  testPip('should go back when the mouse is taken away from him', (
    tester,
  ) async {
    await docked.show();
    press();
    drag(const Offset(-400, 0));

    docked
      ..letGo()
      ..isAnimated = false;

    expect(docked.seat.value, (center: _first, edge: PipEdge.right));
    drag(const Offset(-500, 0));
    expect(place(), _first);
  });

  testPip('should pop away before his window closes', (tester) async {
    await docked.show();
    docked.hide();
    expect(docked.seat.value, isNull);
    await tester.pump(const Duration(milliseconds: 400));
    expect(shown(AppWindow.pip), hasLength(1));

    await tester.pump(const Duration(milliseconds: 200));

    expect(shown(AppWindow.pip), isEmpty);
    expect(pip.isLeaving, isFalse);
  });

  testPip('should stay if something keeps him after all', (tester) async {
    await docked.show();
    docked.hide();
    await tester.pump(const Duration(milliseconds: 200));

    await docked.show();
    await tester.pump(const Duration(seconds: 2));

    expect(shown(AppWindow.pip), hasLength(1));
    expect(docked.seat.value, isNotNull);
  });

  testPip('should be gone at once without animations', (tester) async {
    docked.isAnimated = false;
    await docked.show();
    docked.hide();
    await tester.pump();

    expect(shown(AppWindow.pip), isEmpty);
  });
}
