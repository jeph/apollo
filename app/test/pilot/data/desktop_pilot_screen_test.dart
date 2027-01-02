@TestOn('mac-os || windows')
library;

import 'dart:async';

import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:apollo/pilot/data/desktop_pilot_screen.dart';
import 'package:apollo/pilot/domain/pilot_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/desktop_fakes.dart';

const _area = ClickableBox(left: 0, top: 0, width: 384, height: 150);

void main() {
  late FakeFloatingWindows windows;
  late FakeDisplays displays;
  late FakeComputer computer;
  late DesktopPilotScreen screen;
  late int stops;

  setUp(() {
    windows = FakeFloatingWindows();
    displays = FakeDisplays();
    computer = FakeComputer();
    stops = 0;
    screen = DesktopPilotScreen(
      windows: windows,
      displays: displays,
      computer: computer,
      castMagic: () {},
    );
  });

  Future<FakeFloatingWindow> open() async {
    expect(await screen.showBanner('laptop', onStop: () => stops++), isTrue);
    screen.bannerMeasured(300, 60);
    return windows.opened.last;
  }

  DisplayPoint centerOf(FakeFloatingWindow window) => window.center.point;

  group("Pilot's banner", () {
    test('should start at the top and say when it is stopped', () async {
      final banner = await open();
      screen.stop();

      expect(banner.isShown, isTrue);
      expect(centerOf(banner), (x: 750, y: 70));
      expect(banner.clickable.single, isA<ClickableBox>());
      expect(stops, 1);
    });

    test('should follow the mouse, but stay on the display', () async {
      final banner = await open();
      screen
        ..holdBanner()
        ..dragBanner(100, 200)
        ..dragBanner(110, 210);
      expect(centerOf(banner), (x: 860, y: 280));

      screen.dragBanner(5000, 5000);
      expect(centerOf(banner), (x: 1350, y: 890));
    });

    test('should go along when the display changes', () async {
      final banner = await open();
      screen
        ..holdBanner()
        ..dragBanner(5000, 5000);
      displays.change(
        const DisplayLayout([
          Display(
            id: 'laptop',
            left: 0,
            top: 0,
            width: 1000,
            height: 800,
            free: (left: 0, top: 40, right: 1000, bottom: 800),
          ),
        ]),
      );

      expect(centerOf(banner), (x: 850, y: 770));
    });

    test('should report that it could not be shown', () async {
      windows.failure = .failed;

      expect(await screen.showBanner('laptop', onStop: () {}), isFalse);
    });

    test('should not stay when Pilot ends before it is open', () async {
      windows.opening = Completer();
      final opening = screen.showBanner('laptop', onStop: () {});
      await pumpEventQueue();
      await screen.close();
      windows.opening!.complete();

      expect(await opening, isFalse);
      expect(windows.opened.single.isClosed, isTrue);
    });
  });

  group("Skydive's question", () {
    Future<QuestionView> ask({
      bool isAtTop = false,
      bool isWhole = true,
      bool isUncovered = true,
    }) async {
      final view = screen.showQuestion((title: 'Send', isAtTop: isAtTop));
      await pumpEventQueue();
      screen
        ..cardPlaced(_area, isWhole: isWhole)
        ..cardUncovered(isUncovered: isUncovered);
      return await view;
    }

    test('should be there until it is answered, below the banner', () async {
      final banner = await open();
      expect(await ask(), QuestionView.whole);
      await pumpEventQueue();
      final card = windows.opened.last;

      expect(card.setup.window, AppWindow.pilotQuestion);
      expect(card.setup.height, 920 - 100);
      expect(centerOf(card), (x: 750, y: 510));
      expect(card.clickable, [_area]);
      expect(screen.question.value!.isShown, isTrue);

      final answer = screen.awaitAnswer();
      screen.answer(mayGoOn: true);
      expect(await answer, isTrue);
      await screen.cancelConfirm();
      expect(card.isClosed, isTrue);
      expect(screen.question.value, isNull);
      expect(banner.isClosed, isFalse);
    });

    test('should say when not all of it can be read', () async {
      await open();
      expect(await ask(isWhole: false), QuestionView.cutOff);

      windows.failure = .failed;
      expect(await ask(), QuestionView.nothing);
    });

    const locked = (
      savesPower: false,
      reducesMotion: false,
      isLocked: true,
      isScreenOff: false,
    );
    const off = (
      savesPower: false,
      reducesMotion: false,
      isLocked: false,
      isScreenOff: true,
    );

    test('should be declined once nobody can see it any more', () async {
      await open();
      final seen = computer.current;
      for (final hide in [
        () => computer.change(locked),
        () => computer.change(off),
        () => screen.cardUncovered(isUncovered: false),
      ]) {
        computer.change(seen);
        expect(await ask(), QuestionView.whole);
        final answer = screen.awaitAnswer();
        hide();
        expect(await answer, isFalse);
        await screen.cancelConfirm();
      }
    });

    test('should not count as shown while nobody can see it', () async {
      await open();
      expect(await ask(isUncovered: false), QuestionView.nothing);

      computer.change(off);
      expect(await ask(), QuestionView.nothing);
    });

    test('should be declined when it is taken away', () async {
      await open();
      await ask();
      final answer = screen.awaitAnswer();
      await screen.cancelConfirm();

      expect(await answer, isFalse);
    });

    test('should give way to the next one in the same moment', () async {
      await open();
      await ask();
      final first = windows.opened.last;
      unawaited(screen.cancelConfirm());
      expect(await ask(isAtTop: true), QuestionView.whole);

      expect(first.isClosed, isTrue);
      expect(windows.opened.last.isClosed, isFalse);
      expect(screen.question.value!.isAtTop, isTrue);
    });

    test('should leave with the banner when Pilot ends', () async {
      await open();
      final view = screen.showQuestion((title: 'Send', isAtTop: false));
      await pumpEventQueue();
      await screen.close();

      expect(windows.opened.every((window) => window.isClosed), isTrue);
      expect(await view, isNot(QuestionView.whole));
      expect(await screen.awaitAnswer(), isFalse);
    });
  });
}
