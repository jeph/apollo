import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/call_side.dart';
import 'package:apollo/assistant/presentation/beside_pip.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/appearance_fakes.dart';

const _window = Size(320, 500);

void main() {
  late ValueNotifier<BubbleSide?> side;
  late List<BubbleGesture> chosen;
  late ClickableBox? area;

  setUp(() {
    side = ValueNotifier(null);
    chosen = [];
    area = null;
  });

  Widget build() => BesidePip(
    side: side,
    appearance: AppearanceController(repository: MemoryAppearanceRepository()),
    onChosen: chosen.add,
    onMoved: (box) => area = box,
  );

  Future<void> show(
    WidgetTester tester,
    BesideBubble? content, {
    bool isOnRight = true,
    double bubble = 250,
  }) async {
    side.value = (content: content, isBubbleOnRight: isOnRight, bubble: bubble);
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

  testWidgets('should choose nothing with the keyboard', (tester) async {
    await show(tester, buttons);
    await tester.pumpAndSettle();

    for (final key in [
      LogicalKeyboardKey.tab,
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.enter,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }

    expect(chosen, isEmpty);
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

    testWidgets('should only take clicks until they fold in', (tester) async {
      await show(tester, buttons);
      await tester.pumpAndSettle();
      final mute = tester.getCenter(find.bySemanticsLabel('Mute'));
      await tester.tapAt(mute);
      expect(chosen, [BubbleGesture.toggleMute]);

      side.value = (content: null, isBubbleOnRight: true, bubble: 250);
      await tester.pump();
      await tester.tapAt(mute);
      expect(chosen, hasLength(1));
      await tester.pumpAndSettle();
      expect(find.semantics.byLabel('Mute'), findsNothing);
    });
  });
}
