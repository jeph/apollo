import 'package:apollo/appearance/presentation/ambient_animation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/chat_widget_helpers.dart';

void main() {
  const second = Duration(seconds: 1);
  late List<AnimationController> phases;

  setUp(() => phases = []);

  Widget animation({Duration period = second, bool running = true}) =>
      AmbientAnimation(
        period: period,
        running: running,
        builder: (phase) {
          if (!phases.contains(phase)) phases.add(phase);
          return FadeTransition(opacity: phase, child: const Text('Working'));
        },
      );

  Future<void> show(
    WidgetTester tester,
    List<Widget> animations, {
    bool visible = true,
    bool disableAnimations = false,
  }) => tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: AmbientScope(
          child: TickerMode(
            enabled: visible,
            child: Column(children: animations),
          ),
        ),
      ),
    ),
  );

  void enter(WidgetTester tester, AppLifecycleState state) {
    void change(AppLifecycleState state) =>
        tester.binding.handleAppLifecycleStateChanged(state);
    addTearDown(() => change(AppLifecycleState.resumed));
    change(state);
  }

  group('AmbientAnimation', () {
    testWidgets('should draw 12 frames a second on a 120 Hz display', (
      tester,
    ) async {
      await show(tester, [animation()]);

      expect(await countFrames(tester, second * 10), closeTo(120, 1));
    });

    testWidgets('should share its frames with animations that started at '
        'another time', (tester) async {
      await show(tester, [animation()]);
      await countFrames(tester, const Duration(milliseconds: 130));
      await show(tester, [
        animation(),
        animation(period: const Duration(milliseconds: 1800)),
        animation(period: const Duration(milliseconds: 1333)),
      ]);
      await tester.pump();

      expect(phases, hasLength(3));
      expect(await countFrames(tester, second * 10), closeTo(120, 1));
    });

    testWidgets('should keep the pace of its period', (tester) async {
      await show(tester, [animation(period: const Duration(seconds: 4))]);

      await countFrames(tester, const Duration(milliseconds: 9050));

      expect(phases.single.value, closeTo(0.25, 0.01));
    });

    testWidgets('should stand still at the start when animations are off', (
      tester,
    ) async {
      await show(tester, [animation()]);
      await countFrames(tester, const Duration(milliseconds: 400));
      await show(tester, [animation()], disableAnimations: true);
      await tester.pump();

      expect(await countFrames(tester, second), 0);
      expect(phases.single.value, 0);
    });

    testWidgets('should go back to the start when it stops, and run again '
        'from there', (tester) async {
      await show(tester, [animation()]);
      await countFrames(tester, const Duration(milliseconds: 400));
      await show(tester, [animation(running: false)]);
      await tester.pump();
      expect(await countFrames(tester, second), 0);
      expect(phases.single.value, 0);

      await show(tester, [animation()]);
      await countFrames(tester, const Duration(milliseconds: 260));

      expect(phases.single.value, closeTo(0.25, 0.01));
    });

    testWidgets('should go on where it was after being out of sight', (
      tester,
    ) async {
      await show(tester, [animation()]);
      await countFrames(tester, const Duration(milliseconds: 260));
      await show(tester, [animation()], visible: false);
      await tester.pump();
      expect(await countFrames(tester, second), 0);

      await show(tester, [animation()]);
      await countFrames(tester, const Duration(milliseconds: 260));

      expect(phases.single.value, closeTo(0.5, 0.01));
    });

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      testWidgets('should rest while the app is ${state.name}', (tester) async {
        enter(tester, AppLifecycleState.resumed);
        await show(tester, [animation()]);
        expect(await countFrames(tester, second), closeTo(12, 1));

        enter(tester, state);
        await tester.pump();
        expect(await countFrames(tester, second), 0);

        enter(tester, AppLifecycleState.resumed);
        await tester.pump();
        expect(await countFrames(tester, second), closeTo(12, 1));
      });
    }

    testWidgets('should wait for the focus when it starts without it', (
      tester,
    ) async {
      enter(tester, AppLifecycleState.inactive);
      await show(tester, [animation()]);
      expect(await countFrames(tester, second), 0);

      enter(tester, AppLifecycleState.resumed);
      await tester.pump();
      expect(await countFrames(tester, second), closeTo(12, 1));
    });

    testWidgets('should keep the others running when one is removed', (
      tester,
    ) async {
      await show(tester, [animation(), animation()]);
      await countFrames(tester, const Duration(milliseconds: 400));
      await show(tester, [animation()]);
      expect(await countFrames(tester, second), closeTo(12, 1));

      await show(tester, []);
      await tester.pump();
      expect(await countFrames(tester, second), 0);
    });
  });
}
