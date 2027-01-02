@TestOn('mac-os || windows')
library;

import 'dart:async';

import 'package:apollo/assistant/data/desktop_sheet.dart';
import 'package:apollo/assistant/data/docked_pip.dart';
import 'package:apollo/assistant/data/drop_target.dart';
import 'package:apollo/assistant/data/pip.dart';
import 'package:apollo/assistant/data/pip_handover.dart';
import 'package:apollo/assistant/data/pip_place_store.dart';
import 'package:apollo/assistant/data/pip_window.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/desktop_fakes.dart';

const _frame = Duration(milliseconds: 16);
const DisplayPlace _dock = (display: 'laptop', point: (x: 1473, y: 639));

/// The corner of the sheet's window is at 390, 40 on the laptop, and a logical
/// pixel there has two physical ones.
const OrbPlace _seat = (centerX: 600, centerY: 1400, diameter: 104);
const DisplayPlace _seatPlace = (display: 'laptop', point: (x: 690, y: 740));
const double _seatSize = 52 / 64;

void main() {
  late FakeFloatingWindows windows;
  late FakeDisplays displays;
  late DesktopSheet sheet;
  late Pip pip;
  late DockedPip docked;
  late PipHandover handover;

  /// A future from outside the time of a widget test would never come in it.
  void testHandover(String description, WidgetTesterCallback test) =>
      testWidgets(description, (tester) async {
        SharedPreferencesAsyncPlatform.instance =
            InMemorySharedPreferencesAsync.empty();
        windows = FakeFloatingWindows();
        displays = FakeDisplays();
        sheet = DesktopSheet(windows: windows, displays: displays);
        pip = Pip();
        addTearDown(pip.close);
        docked = DockedPip(
          displays: displays,
          window: PipWindow(windows: windows, displays: displays, pip: pip),
          pip: pip,
          target: DropTarget(windows),
          store: PipPlaceStore(SharedPreferencesAsync()),
          onTap: () {},
          onDropped: () {},
        );
        handover = PipHandover(
          sheet: sheet,
          docked: docked,
          pip: pip,
          dressed: Future.value(),
          sheetPixelRatio: () => 2,
        );
        await test(tester);
        unawaited(sheet.close());
        await docked.vanish();
        await tester.pump(const Duration(seconds: 2));
      }, timeout: const Timeout(Duration(seconds: 30)));

  FakeFloatingWindow window() => windows.opened.lastWhere(
    (open) => open.setup.window == AppWindow.pip && open.isShown,
  );

  Future<void> land() async {
    await handover.enter();
    await handover.showFlight(_seat, isLanded: true);
    handover.follow(seat: _seat);
  }

  /// As [DesktopSheet] does before its sheet slides out.
  Future<bool> close(WidgetTester tester) async {
    unawaited(sheet.close());
    final wasInSheet = handover.isInSheet;
    final sent = handover.sendHome();
    if (wasInSheet) await tester.pump(const Duration(milliseconds: 50));
    return await sent;
  }

  Future<void> fly(WidgetTester tester, {required int frames}) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(_frame);
    }
  }

  testHandover('should fly into the sheet, which then shows him instead of '
      'his own window', (tester) async {
    await docked.show();
    await sheet.open(resume: true);

    expect(await handover.enter(), (
      bubble: null,
      from: (centerX: 2166.0, centerY: 1198.0, diameter: 128.0),
    ));
    expect((window().center, docked.seat.value), (_dock, null));

    await handover.showFlight((
      centerX: 1000,
      centerY: 1300,
      diameter: 116,
    ), isLanded: false);
    expect(window().center, (display: 'laptop', point: (x: 890.0, y: 690.0)));
    expect((pip.size, handover.shownIn.value), (58 / 64, AppWindow.pip));

    await handover.showFlight(_seat, isLanded: true);
    expect(window().center, _seatPlace);
    expect((pip.size, handover.shownIn.value), (_seatSize, AppWindow.sheet));
    expect(window().clickable, isEmpty);

    expect(handover.leftIn.value, AppWindow.pip);
    await tester.pump(const Duration(milliseconds: 50));
    expect(handover.leftIn.value, isNull);
  });

  testHandover('should leave from where the sheet shows him by now and fly '
      'home', (tester) async {
    await docked.show();
    await sheet.open(resume: true);
    await land();
    handover.follow(seat: (centerX: 600, centerY: 1000, diameter: 104));

    expect(await close(tester), isTrue);
    expect(
      (handover.shownIn.value, handover.leftIn.value),
      (AppWindow.pip, null),
    );
    expect(window().center, (display: 'laptop', point: (x: 690.0, y: 540.0)));
    expect((pip.size, docked.seat.value), (_seatSize, null));

    await fly(tester, frames: 10);
    expect(window().center.point.x, inExclusiveRange(690, 1520));
    expect(docked.seat.value, isNull);

    await fly(tester, frames: 20);
    expect(window().center, _dock);
    expect(docked.seat.value, (center: _dock, edge: PipEdge.right));
    expect(pip.size, 1);
    expect(window().clickable, [isA<ClickableCircle>()]);
  });

  testHandover('should turn round when the sheet closes while he flies in', (
    tester,
  ) async {
    await docked.show();
    await sheet.open(resume: true);
    await handover.enter();
    await handover.showFlight((
      centerX: 1000,
      centerY: 1300,
      diameter: 116,
    ), isLanded: false);
    final turned = window().center;

    await close(tester);
    await handover.showFlight(_seat, isLanded: true);

    expect((window().center, handover.shownIn.value), (turned, AppWindow.pip));
    await fly(tester, frames: 30);
    expect(window().center, _dock);
  });

  testHandover('should fly home although the old sheet still tells of his way '
      'in when it opens again', (tester) async {
    await docked.show();
    await sheet.open(resume: true);
    await handover.enter();
    await close(tester);
    unawaited(sheet.open(resume: true));

    await handover.showFlight(_seat, isLanded: true);

    expect(handover.shownIn.value, AppWindow.pip);
    await fly(tester, frames: 30);
    expect(window().center, _dock);
  });

  testHandover('should turn round when the sheet opens while he flies home', (
    tester,
  ) async {
    await docked.show();
    await sheet.open(resume: true);
    await land();
    await close(tester);
    await fly(tester, frames: 5);
    sheet.left();
    await tester.pump();
    final (:display, :point) = window().center;
    expect(point.x, inExclusiveRange(690, 1473));

    await sheet.open(resume: true);
    final (bubble: _, :from) = await handover.enter();

    expect(display, 'laptop');
    expect(from!.centerX, closeTo((point.x - 390) * 2, 0.01));
    await fly(tester, frames: 30);
    expect(window().center.point, point);
  });

  testHandover('should be caught and dragged on his way home', (tester) async {
    await docked.show();
    await sheet.open(resume: true);
    await land();
    await close(tester);
    await fly(tester, frames: 5);
    final caught = window().center.point;
    expect(caught.x, inExclusiveRange(690, 1400));
    final grip = Offset(Pip.reach, Pip.reach);

    docked.onPointer(PointerDownEvent(position: grip));
    await fly(tester, frames: 5);
    expect(window().center.point.x, closeTo(caught.x, 0.01));
    docked.onPointer(PointerMoveEvent(position: grip + const Offset(-50, 20)));

    expect(window().center.point.x, closeTo(caught.x - 50, 0.01));
    expect(window().center.point.y, closeTo(caught.y + 20, 0.01));
    docked.onPointer(const PointerCancelEvent());
    await fly(tester, frames: 400);
    expect(window().center, _dock);
  });

  testHandover('should ignore clicks while he flies in', (tester) async {
    await docked.show();
    await sheet.open(resume: true);
    await handover.enter();
    final before = window().center;

    docked
      ..onPointer(const PointerDownEvent(position: Offset(90, 90)))
      ..onPointer(const PointerMoveEvent(position: Offset(-300, 90)))
      ..onPointer(const PointerUpEvent(position: Offset(-300, 90)));

    expect(window().center, before);
  });

  testHandover('should go at once without animations', (tester) async {
    docked.isAnimated = false;
    await docked.show();
    await sheet.open(resume: true);

    expect((await handover.enter()).from, isNull);
    await tester.pump();
    expect(handover.shownIn.value, AppWindow.sheet);
    handover.follow(seat: _seat);
    await close(tester);

    expect(window().center, _dock);
    expect(docked.seat.value, isNotNull);
  });

  testHandover('should come out of a sheet that opened without him', (
    tester,
  ) async {
    await sheet.open(resume: false);
    expect((await handover.enter()).from, isNull);
    handover.follow(seat: _seat);
    await tester.pump();
    expect(handover.shownIn.value, AppWindow.sheet);
    expect(pip.size, _seatSize);

    expect(await close(tester), isTrue);

    expect(window().center, _seatPlace);
    await fly(tester, frames: 30);
    expect(window().center, _dock);
  });

  testHandover('should stay in the sheet when his window does not open', (
    tester,
  ) async {
    await sheet.open(resume: false);
    await handover.enter();
    handover.follow(seat: _seat);
    await tester.pump();
    windows.failure = FloatingWindowFailure.failed;

    expect(await close(tester), isFalse);

    expect(handover.shownIn.value, AppWindow.sheet);
    sheet.left();
    await tester.pump();
    expect(await handover.end(), isTrue);
    expect(handover.shownIn.value, AppWindow.pip);
  });

  testHandover('should fly to the sheet on another display', (tester) async {
    await docked.show();
    displays.mouse = (display: 'monitor', point: (x: 5, y: 5));
    await sheet.open(resume: true);

    final (bubble: _, :from) = await handover.enter();
    final center = sheet.place.value!.center.point;
    final left = center.x - sheet.place.value!.width / 2;
    expect(from!.centerX, closeTo((1473 - 1500 - left) * 2, 0.01));

    await handover.showFlight(_seat, isLanded: true);
    expect(window().center.display, 'monitor');
    handover.follow(seat: _seat);
    await close(tester);
    await fly(tester, frames: 30);
    expect(window().center, _dock);
  });

  testHandover('should not go into a sheet that closes already', (
    tester,
  ) async {
    await docked.show();
    await sheet.open(resume: true);
    unawaited(sheet.close());

    await expectLater(handover.enter(), throwsA(AssistantFailure.failed));

    expect(docked.seat.value, isNotNull);
  });
}
