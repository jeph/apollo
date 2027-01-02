@TestOn('mac-os || windows')
library;

import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/assistant/data/desktop_call_side.dart';
import 'package:apollo/assistant/data/docked_pip.dart';
import 'package:apollo/assistant/data/pip.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/call_side.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/desktop_fakes.dart';

final LiveApproval _question = (
  promptId: 'p1',
  prompt: ChatApprovalPrompt(
    command: 'rm -rf build',
    actions: const [
      ChatPromptAction(
        label: 'Allow once',
        style: ChatPromptActionStyle.primary,
        choice: 'once',
      ),
    ],
  ),
  isSubmitting: false,
  error: null,
);

AssistantFrame _frame({bool isLive = true, LiveApproval? approval}) => (
  mood: AssistantMood.resting,
  appearance: AppearanceMode.auto,
  reachesBottomEdge: false,
  title: null,
  keepsBubble: false,
  seat: null,
  live: isLive ? const LiveOngoing().bubble : null,
  isChatOn: false,
  approval: approval,
);

PipSeat _seat(String display, double x, {double y = 500}) => (
  center: (display: display, point: (x: x, y: y)),
  edge: x < 100 ? PipEdge.left : PipEdge.right,
);

void main() {
  group('DesktopCallSide', () {
    late FakeFloatingWindows windows;
    late FakeDisplays displays;
    late ValueNotifier<PipSeat?> seat;
    late List<AssistantEvent> told;
    late DesktopCallSide side;

    setUp(() {
      windows = FakeFloatingWindows();
      displays = FakeDisplays();
      seat = ValueNotifier(_seat('laptop', 1475));
      told = [];
      side = DesktopCallSide(
        windows: windows,
        displays: displays,
        seat: seat,
        tell: told.add,
      );
    });

    List<FakeFloatingWindow> shown() => [
      for (final window in windows.opened)
        if (window.isShown && !window.isClosed) window,
    ];

    /// Longer than the buttons need to fold in.
    Future<void> fold() =>
        Future<void>.delayed(const Duration(milliseconds: 250));

    Future<FakeFloatingWindow> openButtons() async {
      side
        ..render(_frame())
        ..toggleButtons();
      await pumpEventQueue();
      return shown().single;
    }

    test('should only show something once Pip is clicked', () async {
      side.render(_frame());
      await pumpEventQueue();
      expect(windows.opened, isEmpty);

      final window = await openButtons();
      expect(window.setup.window, AppWindow.beside);
      expect(window.setup.mayTakeFocus, isFalse);
      expect(side.side.value?.content, isA<ButtonsBesideBubble>());
    });

    test('should fold the buttons in before the window hides', () async {
      final window = await openButtons();

      side.toggleButtons();
      await pumpEventQueue();
      expect(side.side.value?.content, isNull);
      expect(window.isShown, isTrue);

      await fold();
      expect(window.isShown, isFalse);
      expect(window.isClosed, isFalse);
    });

    test('should hide although the call goes on changing', () async {
      final window = await openButtons();

      side.toggleButtons();
      for (var i = 0; i < 6; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        side.render(_frame());
      }

      expect(window.isShown, isFalse);
    });

    test('should keep buttons that open again while they fold in', () async {
      final window = await openButtons();

      side.toggleButtons();
      await pumpEventQueue();
      side.toggleButtons();
      await fold();

      expect(window.isShown, isTrue);
      expect(windows.opened, hasLength(1));
    });

    test('should lie next to Pip, inside the free area', () async {
      final window = await openButtons();

      final (:center, :width, :height) = (
        center: window.setup.center,
        width: window.setup.width,
        height: window.setup.height,
      );
      final right = center.point.x + width / 2;
      expect(right, lessThan(1475 - Pip.diameter / 2));
      expect(right, greaterThan(1475 - Pip.diameter / 2 - 20));
      expect(center.point.y - height / 2, greaterThanOrEqualTo(40));
      expect(center.point.y + height / 2, lessThanOrEqualTo(920));
      expect(
        center.point.y - height / 2 + side.side.value!.bubble,
        closeTo(500, 0.01),
      );
    });

    test('should change sides with Pip', () async {
      final window = await openButtons();

      seat.value = _seat('laptop', 25);
      await pumpEventQueue();

      expect(side.side.value?.isBubbleOnRight, isFalse);
      expect(window.center.point.x - window.setup.width / 2, greaterThan(25));
      expect(windows.opened, hasLength(1));
    });

    test('should open a window that fits another display', () async {
      final window = await openButtons();

      seat.value = _seat('monitor', 2475);
      await pumpEventQueue();

      expect(window.isClosed, isTrue);
      expect(shown().single.center.display, 'monitor');
      expect(shown().single.setup.height, greaterThan(window.setup.height));
    });

    test('should be gone at once when Pip moves', () async {
      final window = await openButtons();

      seat.value = null;
      await pumpEventQueue();
      expect(window.isShown, isFalse);

      seat.value = _seat('laptop', 25);
      await pumpEventQueue();
      expect(window.isShown, isFalse);
    });

    test('should bring a question back once Pip has moved', () async {
      side.render(_frame(approval: _question));
      await pumpEventQueue();
      expect(shown(), hasLength(1));

      final showings = side.side.value!.showings;
      seat.value = null;
      await pumpEventQueue();
      expect(shown(), isEmpty);

      seat.value = _seat('laptop', 25);
      await pumpEventQueue();
      expect(shown(), hasLength(1));
      expect(side.side.value?.content, QuestionBesideBubble(_question));
      expect(side.side.value?.showings, showings + 1);
    });

    test('should close the buttons for a question', () async {
      await openButtons();

      side.render(_frame(approval: _question));
      await pumpEventQueue();
      expect(side.side.value?.content, isA<QuestionBesideBubble>());

      side.render(_frame());
      await fold();
      expect(shown(), isEmpty);
    });

    test('should close the buttons after a click elsewhere', () async {
      final window = await openButtons();

      window.clickOutside();
      await fold();
      expect(window.isShown, isFalse);

      side.toggleButtons();
      await pumpEventQueue();
      expect(window.isShown, isTrue);
    });

    test('should keep a question after a click elsewhere', () async {
      side.render(_frame(approval: _question));
      await pumpEventQueue();

      shown().single.clickOutside();
      await fold();

      expect(shown(), hasLength(1));
    });

    test('should tell what was chosen, and close the buttons', () async {
      final window = await openButtons();

      side.choose(BubbleGesture.toggleMute);
      expect(
        told.single,
        isA<BubbleTouched>().having(
          (it) => it.gesture,
          'gesture',
          BubbleGesture.toggleMute,
        ),
      );

      await fold();
      expect(window.isShown, isFalse);
    });

    test('should close its window after the call', () async {
      final window = await openButtons();

      side.render(_frame(isLive: false));
      await fold();
      expect(window.isClosed, isTrue);

      side.render(_frame());
      await pumpEventQueue();
      expect(shown(), isEmpty);
    });

    test('should try again after a window could not open', () async {
      windows.failure = FloatingWindowFailure.failed;
      side
        ..render(_frame())
        ..toggleButtons();
      await pumpEventQueue();
      expect(windows.opened, isEmpty);

      windows.failure = null;
      side.render(_frame(approval: _question));
      await pumpEventQueue();
      expect(shown(), hasLength(1));
    });
  });
}
