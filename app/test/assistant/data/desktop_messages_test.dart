import 'dart:async';

import 'package:apollo/assistant/data/desktop_messages.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/desktop_fakes.dart';

void main() {
  group('DesktopMessages', () {
    late FakeFloatingWindows windows;
    late FakeDisplays displays;
    late List<String> announced;

    /// Has to come from the test, whose clock its waits then follow.
    DesktopMessages create() => DesktopMessages(
      windows: windows,
      displays: displays,
      announce: announced.add,
    );

    setUp(() {
      windows = FakeFloatingWindows();
      displays = FakeDisplays();
      announced = [];
    });

    testWidgets('should show one on the display with the pointer, without '
        'getting in the way', (tester) async {
      displays.mouse = (display: 'monitor', point: (x: 9, y: 9));
      final messages = create();

      await messages.show('Live hung up');

      expect(messages.text.value, 'Live hung up');
      expect(announced, ['Live hung up']);
      expect(windows.opened.single.isShown, isTrue);
      expect(windows.opened.single.setup, (
        window: AppWindow.message,
        width: 480.0,
        height: 96.0,
        center: (display: 'monitor', point: (x: 1250.0, y: 1328.0)),
        clickable: const <ClickableArea>[],
        mayTakeFocus: false,
        reportsOutsideClicks: false,
        hiddenFromPictures: true,
      ));
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('should take it away by itself', (tester) async {
      await create().show('Live hung up');

      await tester.pump(const Duration(seconds: 3));
      expect(windows.opened.single.isShown, isTrue);

      await tester.pump(const Duration(seconds: 1));
      expect(windows.opened.single.isClosed, isTrue);
    });

    testWidgets('should take it away even if showing it never ends', (
      tester,
    ) async {
      windows.showing = Completer<void>().future;
      unawaited(create().show('Live hung up'));

      await tester.pump(const Duration(seconds: 3));
      expect(windows.opened.single.isShown, isTrue);

      await tester.pump(const Duration(seconds: 1));
      expect(windows.opened.single.isClosed, isTrue);
    });

    testWidgets('should give the next one its full time', (tester) async {
      final messages = create();
      await messages.show('First');
      await tester.pump(const Duration(seconds: 3));

      await messages.show('Second');
      expect(messages.text.value, 'Second');
      expect(windows.opened.map((window) => window.isShown), [false, true]);

      await tester.pump(const Duration(seconds: 3));
      expect(windows.opened.last.isShown, isTrue);

      await tester.pump(const Duration(seconds: 1));
      expect(windows.opened.last.isClosed, isTrue);
    });

    testWidgets('should show the next one after one that failed', (
      tester,
    ) async {
      windows.failure = FloatingWindowFailure.unavailable;
      final messages = create();
      await expectLater(
        messages.show('First'),
        throwsA(FloatingWindowFailure.unavailable),
      );
      windows.failure = null;

      await messages.show('Second');

      expect(windows.opened.single.isShown, isTrue);
      await tester.pump(const Duration(seconds: 4));
    });
  });
}
