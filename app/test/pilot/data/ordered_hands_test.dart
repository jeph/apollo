import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/pilot/data/ordered_hands.dart';
import 'package:apollo/pilot/domain/computer_hands.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Hands() extends Fake implements ComputerHands {
  final done = <String>[];
  HandsFailure? failure;

  @override
  Future<void> moveTo(DisplayPlace place) => _do('move $place');

  @override
  Future<void> pressButton(MouseButton button, {int clickCount = 1}) =>
      _do('press ${button.name} $clickCount');

  @override
  Future<void> pressKey(ComputerKey key) => _do(switch (key) {
    CharacterKey(:final character) => 'key $character',
    SpecialKey(:final name) => 'special $name',
  });

  @override
  Future<void> useShortcut(SystemShortcut shortcut) => _do(shortcut.name);

  Future<void> _do(String what) async {
    done.add(what);
    if (failure case final failure?) throw failure;
  }
}

void main() {
  group('OrderedHands', () {
    final hands = _Hands();
    final ordered = OrderedHands(hands, 'laptop');

    test('should carry out steps on the display that Skydive sees', () async {
      final answers = [
        for (final step in const [
          {'do': 'moveTo', 'x': 12, 'y': 30},
          {'do': 'pressButton', 'button': 'right', 'clickCount': 2},
          {'do': 'pressKey', 'special': 'pageDown'},
          {'do': 'pressKey', 'character': 'ß'},
          {'do': 'useShortcut', 'shortcut': 'allWindows'},
        ])
          await ordered.carryOut(step),
      ];

      expect(hands.done, [
        'move ${(display: 'laptop', point: (x: 12.0, y: 30.0))}',
        'press right 2',
        'special pageDown',
        'key ß',
        'allWindows',
      ]);
      expect(answers, everyElement(isNull));
    });

    test('should name the failure', () async {
      hands.failure = HandsFailure.protectedInput;

      expect(
        await ordered.carryOut(const {'do': 'pressKey', 'special': 'enter'}),
        'protectedInput',
      );
    });
  });
}
