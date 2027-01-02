import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:apollo/pilot/data/ink_window.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/desktop_fakes.dart';

void main() {
  group('InkWindow', () {
    final [laptop, monitor] = FakeDisplays().current.displays;
    late FakeFloatingWindows windows;
    late InkWindow ink;

    setUp(() {
      windows = FakeFloatingWindows();
      ink = InkWindow(windows);
    });

    test('should cover the whole display and take no clicks', () async {
      await ink.cover(monitor);

      final FakeFloatingWindow(:setup, :isShown) = windows.opened.single;
      expect(isShown, isTrue);
      expect((setup.width, setup.height), (2500, 1400));
      expect(setup.center, (display: 'monitor', point: (x: 1250.0, y: 700.0)));
      expect(setup.clickable, isEmpty);
      expect(setup.mayTakeFocus, isFalse);
    });

    test('should move to another display with a window of its own', () async {
      final first = ink.cover(laptop);
      final second = ink.cover(monitor);
      await Future.wait([first, second]);

      expect(
        [for (final window in windows.opened) window.isClosed],
        [true, false],
      );
    });

    test('should close a window that is still opening', () async {
      final opening = ink.cover(laptop);
      await ink.close();
      await opening;

      expect(windows.opened.single.isClosed, isTrue);
    });

    test('should open again after it once failed', () async {
      windows.failure = FloatingWindowFailure.failed;
      await expectLater(ink.cover(laptop), throwsA(windows.failure));
      windows.failure = null;
      await ink.cover(laptop);

      expect(windows.opened.single.isShown, isTrue);
    });
  });
}
