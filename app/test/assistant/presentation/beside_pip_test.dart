import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/call_side.dart';
import 'package:apollo/assistant/presentation/beside_pip.dart';
import 'package:apollo/chat/domain/approval_wording.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/appearance_fakes.dart';

const _pause = Duration(seconds: 1);
const _window = Size(320, 500);

LiveApproval _ask(
  String command, {
  String id = 'p1',
  bool isSubmitting = false,
  String? error,
}) => (
  promptId: id,
  prompt: ChatApprovalPrompt(
    command: command,
    reason: 'It deletes files.',
    actions: const [
      ChatPromptAction(
        label: 'Allow once',
        style: ChatPromptActionStyle.primary,
        choice: 'once',
      ),
      ChatPromptAction(
        label: 'This session',
        style: ChatPromptActionStyle.secondary,
        choice: 'session',
      ),
      ChatPromptAction(
        label: 'Always',
        style: ChatPromptActionStyle.secondary,
        choice: 'always',
      ),
      ChatPromptAction(
        label: 'Deny',
        style: ChatPromptActionStyle.danger,
        choice: 'deny',
      ),
    ],
  ),
  isSubmitting: isSubmitting,
  error: error,
);

void main() {
  late ValueNotifier<BubbleSide?> side;
  late List<BubbleGesture> chosen;
  late List<String> answers;
  late ClickableBox? area;

  setUp(() {
    side = ValueNotifier(null);
    chosen = [];
    answers = [];
    area = null;
  });

  Widget build() => BesidePip(
    side: side,
    appearance: AppearanceController(repository: MemoryAppearanceRepository()),
    pause: _pause,
    onChosen: chosen.add,
    onAnswered: (_, choice) => answers.add(choice),
    onMoved: (box) => area = box,
  );

  Future<void> show(
    WidgetTester tester,
    BesideBubble? content, {
    bool isOnRight = true,
    double bubble = 250,
    int showings = 1,
  }) async {
    side.value = (
      content: content,
      showings: showings,
      isBubbleOnRight: isOnRight,
      bubble: bubble,
    );
    tester.view
      ..physicalSize = _window
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(build());
    await tester.pump();
  }

  final buttons = ButtonsBesideBubble(
    callButtons(isChatOn: false, isMuted: false),
  );
  Rect clickable() =>
      .fromLTWH(area!.left, area!.top, area!.width, area!.height);

  group('The keyboard', () {
    for (final (String name, BesideBubble content) in [
      ('a question', QuestionBesideBubble(_ask('ls'))),
      ('the buttons', buttons),
    ]) {
      testWidgets('should not choose anything in $name', (tester) async {
        await show(tester, content);
        for (final wait in [Duration.zero, _pause]) {
          await tester.pumpAndSettle(wait + const Duration(milliseconds: 1));
          for (final key in [
            LogicalKeyboardKey.tab,
            LogicalKeyboardKey.space,
            LogicalKeyboardKey.arrowDown,
            LogicalKeyboardKey.enter,
          ]) {
            await tester.sendKeyEvent(key);
            await tester.pump();
          }
        }

        expect(answers, isEmpty);
        expect(chosen, isEmpty);
      });
    }
  });

  group('The buttons', () {
    for (final isOnRight in [true, false]) {
      testWidgets('should have the chat next to Pip, '
          '${isOnRight ? 'on his left' : 'on his right'}', (tester) async {
        await show(tester, buttons, isOnRight: isOnRight);
        await tester.pumpAndSettle();

        final places = [
          for (final label in ['Chat', 'Mute', 'Hang up'])
            tester.getRect(find.bySemanticsLabel(label)),
        ];
        final fromPip = [
          for (final place in places)
            if (isOnRight) _window.width - place.right else place.left,
        ];
        expect(fromPip.first, 0);
        expect(fromPip, orderedEquals([...fromPip]..sort()));
        expect(
          clickable(),
          places.reduce((all, place) => all.expandToInclude(place)),
        );
        expect(clickable().center.dy, 250);
      });
    }

    testWidgets('should stay in the window beside a Pip at its end', (
      tester,
    ) async {
      await show(tester, buttons, bubble: 495);

      expect(clickable().bottom, _window.height);
    });

    testWidgets('should show the name of a button under the mouse', (
      tester,
    ) async {
      await show(tester, buttons);
      await tester.pumpAndSettle();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);

      await mouse.moveTo(tester.getCenter(find.byIcon(Icons.mic_none_rounded)));
      await tester.pumpAndSettle();

      expect(find.text('Mute'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('should come and go at once with reduced motion', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      double opacity() => tester.widget<Opacity>(find.byType(Opacity)).opacity;

      await show(tester, buttons);
      expect(opacity(), 1);

      side.value = (
        content: null,
        showings: 1,
        isBubbleOnRight: true,
        bubble: 250,
      );
      await tester.pump();
      await tester.pump();
      expect(opacity(), 0);
    });

    testWidgets('should only take clicks until they fold in', (tester) async {
      await show(tester, buttons);
      await tester.pumpAndSettle();
      final mute = tester.getCenter(find.bySemanticsLabel('Mute'));
      await tester.tapAt(mute);
      expect(chosen, [BubbleGesture.toggleMute]);

      side.value = (
        content: null,
        showings: 1,
        isBubbleOnRight: true,
        bubble: 250,
      );
      await tester.pump();
      await tester.tapAt(mute);
      expect(chosen, hasLength(1));
      await tester.pumpAndSettle();
      expect(find.semantics.byLabel('Mute'), findsNothing);
    });
  });

  group('A question', () {
    testWidgets('should not take an answer in its first second', (
      tester,
    ) async {
      await show(tester, QuestionBesideBubble(_ask('rm -rf build')));

      await tester.pump(const Duration(milliseconds: 900));
      await tester.tap(find.text('Allow once'), warnIfMissed: false);
      // That click starts the second again.
      await tester.pump(const Duration(milliseconds: 900));
      await tester.tap(find.text('Allow once'), warnIfMissed: false);
      expect(answers, isEmpty);

      await tester.pump(_pause);
      await tester.tap(find.text('Allow once'));
      expect(answers, ['once']);
      await tester.pumpAndSettle();
    });

    testWidgets('should ignore a press that began too early', (tester) async {
      await show(tester, QuestionBesideBubble(_ask('rm -rf build')));

      final press = await tester.startGesture(
        tester.getCenter(find.text('Allow once')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(_pause * 2);
      await press.up();

      expect(answers, isEmpty);
    });

    testWidgets('should rest again for the next command', (tester) async {
      await show(tester, QuestionBesideBubble(_ask('ls')));
      await tester.pump(_pause);

      await show(tester, QuestionBesideBubble(_ask('rm -rf build', id: 'p2')));
      await tester.tap(find.text('Allow once'), warnIfMissed: false);

      expect(answers, isEmpty);
      await tester.pump(_pause);
    });

    testWidgets('should rest again when its window comes up again', (
      tester,
    ) async {
      await show(tester, QuestionBesideBubble(_ask('ls')));
      await tester.pump(_pause);

      await show(tester, QuestionBesideBubble(_ask('ls')), showings: 2);
      await tester.tap(find.text('Allow once'), warnIfMissed: false);

      expect(answers, isEmpty);
      await tester.pump(_pause);
    });

    testWidgets('should rest again when an error moves its buttons', (
      tester,
    ) async {
      await show(tester, QuestionBesideBubble(_ask('ls')));
      await tester.pump(_pause);

      await show(tester, QuestionBesideBubble(_ask('ls', error: 'Try again.')));
      await tester.tap(find.text('Allow once'), warnIfMissed: false);
      expect(answers, isEmpty);

      await tester.pump(_pause);
      await tester.tap(find.text('Allow once'));
      expect(answers, ['once']);
      await tester.pumpAndSettle();
    });

    testWidgets('should not be answered twice', (tester) async {
      await show(tester, QuestionBesideBubble(_ask('ls')));
      await tester.pump(_pause);

      await show(tester, QuestionBesideBubble(_ask('ls', isSubmitting: true)));
      await tester.pump(_pause);
      await tester.tap(find.text('Allow once'));

      expect(answers, isEmpty);
    });

    testWidgets('should show all of a command, also what hides', (
      tester,
    ) async {
      await show(tester, QuestionBesideBubble(_ask('ls \u202e# mr')));

      expect(find.text('ls <U+202E># mr'), findsOne);
      expect(find.text(approvalTooLong), findsNothing);
      expect(clickable().width, _window.width);
      expect(clickable().contains(tester.getCenter(find.text('Deny'))), isTrue);
      await tester.pump(_pause);
    });

    testWidgets('should only be denied here when it does not fit', (
      tester,
    ) async {
      final command = [for (var i = 0; i < 60; i++) 'rm file$i'].join('\n');
      await show(tester, QuestionBesideBubble(_ask(command)));
      await tester.pumpAndSettle(_pause);

      expect(find.text(approvalTooLong), findsOne);
      expect(find.text('Allow once'), findsNothing);
      expect(find.text('This session'), findsNothing);
      expect(clickable().height, lessThan(_window.height));

      await tester.tap(find.text(approvalOpenChat));
      await tester.tap(find.text('Deny'));
      expect(chosen, [BubbleGesture.openChat]);
      expect(answers, ['deny']);
      await tester.pumpAndSettle();
    });

    testWidgets('should be shown in full again in a bigger window', (
      tester,
    ) async {
      final command = [for (var i = 0; i < 20; i++) 'rm file$i'].join('\n');
      await show(tester, QuestionBesideBubble(_ask(command)));
      expect(find.text(approvalTooLong), findsOne);

      tester.view.physicalSize = const Size(320, 900);
      await tester.pump();
      await tester.pump();

      expect(find.text('Allow once'), findsOne);
      await tester.pump(_pause);
    });
  });
}
