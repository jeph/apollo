@TestOn('mac-os || windows')
library;

import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:apollo/desktop/presentation/window_state.dart';
import 'package:apollo/pilot/data/desktop_pilot_screen.dart';
import 'package:apollo/pilot/domain/pilot_screen.dart';
import 'package:apollo/pilot/presentation/pilot_windows.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/appearance_fakes.dart';
import '../../support/desktop_fakes.dart';

const _pause = Duration(seconds: 1);

void main() {
  late FakeFloatingWindows windows;
  late DesktopPilotScreen screen;
  late AppearanceController appearance;
  late int stops;
  late ValueNotifier<AppWindowState?> cardState;

  setUp(() {
    windows = FakeFloatingWindows();
    stops = 0;
    cardState = ValueNotifier((isVisible: true, hasFocus: false));
    appearance = AppearanceController(repository: MemoryAppearanceRepository());
  });

  /// Not in [setUp], which the time of a widget test doesn't reach.
  void start() => screen = DesktopPilotScreen(
    windows: windows,
    displays: FakeDisplays(),
    computer: FakeComputer(),
    castMagic: () {},
  );

  Future<void> show(WidgetTester tester, Widget window, Size size) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await screen.showBanner('laptop', onStop: () => stops++);
    await tester.pumpWidget(window);
    await tester.pump();
  }

  Future<QuestionView> ask(
    WidgetTester tester, {
    String title = 'Send the message',
    Size size = const Size(384, 400),
  }) async {
    await show(
      tester,
      WindowStateScope(
        state: cardState,
        child: PilotQuestionWindow(
          screen: screen,
          appearance: appearance,
          pause: _pause,
        ),
      ),
      size,
    );
    final view = screen.showQuestion((title: title, isAtTop: false));
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump();
    }
    return await view;
  }

  Future<void> pressKeys(WidgetTester tester) async {
    for (final key in [
      LogicalKeyboardKey.tab,
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.escape,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }
  }

  group("Pilot's banner", () {
    Future<FakeFloatingWindow> showBanner(WidgetTester tester) async {
      start();
      await show(
        tester,
        PilotBannerWindow(screen: screen, appearance: appearance),
        const Size(384, 120),
      );
      return windows.opened.single;
    }

    testWidgets('should stop Pilot with a click, but not with a key', (
      tester,
    ) async {
      await showBanner(tester);
      await pressKeys(tester);
      expect(stops, 0);

      expect(find.text('Pilot is on'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Stop Pilot'));
      expect(stops, 1);
    });

    testWidgets('should take clicks only where it is, and be moved', (
      tester,
    ) async {
      final window = await showBanner(tester);
      final area = window.clickable.single as ClickableBox;
      expect(area.width, lessThan(384));
      expect(area.left + area.width / 2, closeTo(192, 1));

      final before = window.center.point;
      await tester.timedDrag(
        find.text('Pilot is on'),
        const Offset(50, 80),
        const Duration(milliseconds: 200),
      );
      final after = window.center.point;
      expect(after.y - before.y, closeTo(80, 20));
      expect(stops, 0);
    });
  });

  group("Skydive's question", () {
    testWidgets('should take a yes only after a pause, and a no at once', (
      tester,
    ) async {
      start();
      expect(await ask(tester), QuestionView.whole);
      final answer = screen.awaitAnswer();
      bool? answered;
      await tester.tap(find.text('Do it now'), warnIfMissed: false);
      final _ = answer.then((mayGoOn) => answered = mayGoOn);
      await tester.pump(const Duration(milliseconds: 900));
      await tester.tap(find.text('Do it now'), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 900));
      await tester.tap(find.text('Do it now'), warnIfMissed: false);
      await tester.pump();
      expect(answered, isNull);

      await tester.pump(_pause);
      await tester.tap(find.text('Do it now'));
      expect(await answer, isTrue);

      // Skydive can ask the same again at once.
      await screen.cancelConfirm();
      expect(await ask(tester), QuestionView.whole);
      final again = screen.awaitAnswer();
      await tester.tap(find.text('Do it now'), warnIfMissed: false);
      await tester.tap(find.text('Cancel'));
      expect(await again, isFalse);
    });

    testWidgets('should be declined when its window is covered', (
      tester,
    ) async {
      start();
      await ask(tester);
      final answer = screen.awaitAnswer();
      cardState.value = (isVisible: false, hasFocus: false);

      expect(await answer, isFalse);
    });

    testWidgets('should ignore the keyboard', (tester) async {
      start();
      await ask(tester);
      var isAnswered = false;
      final _ = screen.awaitAnswer().then((_) => isAnswered = true);
      await tester.pump(_pause);
      await pressKeys(tester);

      expect(isAnswered, isFalse);
    });

    testWidgets('should only be declined when it does not fit', (tester) async {
      start();
      final view = await ask(
        tester,
        title: 'Send ${'a very long message ' * 60}',
        size: const Size(384, 300),
      );

      expect(view, QuestionView.cutOff);
      expect(find.text('Do it now'), findsNothing);
      expect(find.text('Cancel'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
