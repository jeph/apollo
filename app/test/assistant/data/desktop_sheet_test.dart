import 'dart:async';

import 'package:apollo/assistant/data/desktop_sheet.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/desktop_fakes.dart';

void main() {
  group('DesktopSheet', () {
    late FakeFloatingWindows windows;
    late FakeDisplays displays;
    late DesktopSheet sheet;
    late List<AssistantEvent> events;

    setUp(() {
      windows = FakeFloatingWindows();
      displays = FakeDisplays();
      sheet = DesktopSheet(windows: windows, displays: displays);
      events = [];
      sheet.events.listen((event) {
        events.add(event);
        if (event is AssistantClosed) scheduleMicrotask(sheet.left);
      });
    });

    test('should open the sheet on the display with the pointer', () async {
      displays.mouse = (display: 'monitor', point: (x: 9, y: 9));

      await sheet.open(resume: true);

      expect(windows.opened.single.setup.center.display, 'monitor');
      expect(windows.opened.single.isShown, isTrue);
      expect(events, [const AssistantOpened(resume: true)]);
    });

    test('should open and close with the shortcut', () async {
      await sheet.toggle();
      await sheet.toggle();

      expect(windows.opened.single.isClosed, isTrue);
      expect(events, [
        const AssistantOpened(resume: false),
        const AssistantClosed(),
      ]);
    });

    test('should stay open when the shortcut ends a call', () async {
      var isInCall = true;
      sheet.isInCall = () => isInCall;
      await sheet.open(resume: true);

      await sheet.toggle();

      expect(windows.opened.single.isShown, isTrue);
      expect(events, [
        const AssistantOpened(resume: true),
        const AssistantOpened(resume: false),
      ]);

      isInCall = false;
      await sheet.toggle();
      expect(windows.opened.single.isClosed, isTrue);
    });

    testWidgets('should keep its window until the sheet has slid out', (
      tester,
    ) async {
      final slow = DesktopSheet(windows: windows, displays: displays);
      await slow.open(resume: true);

      unawaited(slow.close());
      await tester.pump(const Duration(milliseconds: 100));
      expect(windows.opened.single.isShown, isTrue);

      slow.left();
      await tester.pump();
      expect(windows.opened.single.isShown, isFalse);
    });

    testWidgets('should close its window even if the sheet never slides out', (
      tester,
    ) async {
      final stuck = DesktopSheet(windows: windows, displays: displays);
      await stuck.open(resume: true);

      unawaited(stuck.close());
      await tester.pump(const Duration(seconds: 2));

      expect(windows.opened.single.isClosed, isTrue);
    });

    test('should open again right after it was closed', () async {
      await sheet.open(resume: true);
      final closing = sheet.close();
      final opening = sheet.toggle();
      await (closing, opening).wait;

      expect(windows.opened.map((window) => window.isShown), [false, true]);
    });

    test('should close after a click outside', () async {
      await sheet.open(resume: true);

      windows.opened.single.clickOutside();
      await pumpEventQueue();

      expect(windows.opened.single.isClosed, isTrue);
      expect(events.last, const AssistantClosed());
    });

    test('should stay after a click in a question of the system', () async {
      final answer = Completer<void>();
      await sheet.open(resume: true);
      final question = sheet.keepDuring(() => answer.future);

      windows.opened.single.clickOutside();
      await pumpEventQueue();
      expect(windows.opened.single.isShown, isTrue);

      answer.complete();
      await question;
      windows.opened.single.clickOutside();
      await pumpEventQueue();
      expect(windows.opened.single.isShown, isFalse);
    });

    test('should stay after a click in a dialog to choose files', () async {
      await sheet.open(resume: true);
      final window = windows.opened.single;

      await sheet.setHasDialog(hasDialog: true);
      window.clickOutside();
      await pumpEventQueue();
      expect(window.hasDialog, isTrue);
      expect(window.isShown, isTrue);

      await sheet.setHasDialog(hasDialog: false);
      expect(window.hasDialog, isFalse);
      window.clickOutside();
      await pumpEventQueue();
      expect(window.isShown, isFalse);
    });

    test('should open only once when asked again meanwhile', () async {
      windows.opening = Completer<void>();
      final first = sheet.open(resume: true);
      final second = sheet.open(resume: true);
      windows.opening!.complete();
      await (first, second).wait;

      expect(windows.opened, hasLength(1));
      expect(events, hasLength(1));
    });

    test('should leave nothing behind when closed while opening', () async {
      windows.opening = Completer<void>();
      final opening = sheet.open(resume: true);
      final closing = sheet.close();
      windows.opening!.complete();
      await (opening, closing).wait;

      expect(windows.opened.single.isShown, isFalse);
      expect(windows.opened.single.isClosed, isTrue);
      expect(events, isEmpty);
    });

    test('should try again after the window could not open', () async {
      windows.failure = FloatingWindowFailure.failed;
      await expectLater(
        sheet.open(resume: true),
        throwsA(AssistantFailure.failed),
      );
      windows.failure = null;

      await sheet.open(resume: true);

      expect(events, [const AssistantOpened(resume: true)]);
    });

    test('should try again after there was no display for a moment', () async {
      displays.failure = const FormatException('No display');
      for (var attempt = 0; attempt < 2; attempt++) {
        await expectLater(sheet.toggle(), throwsA(AssistantFailure.failed));
      }
      displays.failure = null;

      await sheet.toggle();

      expect(windows.opened.single.isShown, isTrue);
    });

    test('should show no window when Apollo refuses the sheet', () async {
      sheet.events.listen((event) {
        if (event is AssistantOpened) unawaited(sheet.close());
      });

      await sheet.toggle();
      await pumpEventQueue();

      expect(windows.opened.single.focusRequests, 0);
      expect(windows.opened.single.isClosed, isTrue);
    });

    test('should close when its display goes away', () async {
      displays.mouse = (display: 'monitor', point: (x: 9, y: 9));
      await sheet.open(resume: true);

      displays.change(DisplayLayout([displays.current.main]));
      await pumpEventQueue();

      expect(windows.opened.single.isClosed, isTrue);
    });

    test('should stay when another display goes away', () async {
      await sheet.open(resume: true);

      displays.change(DisplayLayout([displays.current.main]));
      await pumpEventQueue();

      expect(windows.opened.single.isShown, isTrue);
    });

    test('should take clicks only where the sheet is', () async {
      const area = ClickableBox(left: 40, top: 300, width: 640, height: 500);
      await sheet.open(resume: true);

      sheet.showAt(area);
      await pumpEventQueue();

      expect(windows.opened.single.clickable, [area]);
    });
  });
}
