@TestOn('mac-os || windows')
library;

import 'package:apollo/assistant/data/pip.dart';
import 'package:apollo/assistant/domain/pip_hat.dart';
import 'package:apollo/assistant/domain/pip_hat_rotation.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:flutter_test/flutter_test.dart';

const BubbleLook _muted = (
  look: LiveLook.listening,
  isMuted: true,
  isOnHold: false,
  isHermesWorking: false,
);

void main() {
  group('Pip', () {
    late Pip pip;
    var now = Duration.zero;

    setUp(() => pip = Pip());
    tearDown(() => pip.close());

    /// Draws him until he rests, or for [limit].
    double? settle([Duration limit = const Duration(seconds: 20)]) {
      final end = now + limit;
      double? rate = 60;
      while (rate != null && now < end) {
        now += Duration(microseconds: (1e6 / rate).round());
        rate = pip.draw(now, 60, 2);
        pip.takeFrame();
      }
      return rate;
    }

    test('should draw himself in the hat that he wears', () {
      pip
        ..wear(PipHat.wizard)
        ..draw(now, 60, 2);

      expect(pip.takeFrame(), isNotEmpty);
      expect(pip.shaderNames, containsAll(Pip.shadersOf(PipHat.wizard)));
      expect([
        ...Pip.shaders,
        ...Pip.shadersOf(PipHat.wizard),
      ], containsAll(pip.shaderNames));
    });

    test('should have room for the tallest hat in his window', () {
      expect(Pip.reach, greaterThan(Pip.diameter));
    });

    test('should stand still when nothing may move', () {
      pip.follow((isAnimated: false, savesPower: false, isLocked: false));

      expect(pip.draw(now, 60, 2), isNull);
    });

    test('should want frames that fit the display', () {
      pip.feel(PipMood.working);

      final rate = pip.draw(now, 120, 2);

      expect(rate, isNotNull);
      expect(120 / rate! % 1, 0);
    });

    test('should ask for a frame when a look changes', () {
      var frames = 0;
      pip
        ..addListener(() => frames++)
        ..feel(PipMood.unread)
        ..wear(PipHat.beanie)
        ..live(_muted)
        ..turnFrom(PipEdge.right)
        ..size = 0.5
        ..spot = (x: 100, y: 200, scale: 1);

      expect(frames, 6);
    });

    test('should only wake for a sound while he rests', () {
      var frames = 0;
      pip
        ..follow((isAnimated: true, savesPower: true, isLocked: false))
        ..live(_muted);
      settle();
      pip
        ..addListener(() => frames++)
        ..hear(user: 0, voice: 0);
      expect(frames, 0);

      pip.hear(user: 0, voice: 0.5);

      expect(frames, 1);
    });

    test('should take out his wand in a call and put it away again', () {
      int steps() {
        pip.draw(now += const Duration(milliseconds: 300), 60, 2);
        return pip.takeFrame().length;
      }

      pip
        ..turnFrom(PipEdge.right)
        ..live(_muted);
      settle();
      final resting = steps();

      pip.cast();
      steps();
      expect(steps(), greaterThan(resting));

      settle();
      expect(steps(), resting);

      pip
        ..follow((isAnimated: true, savesPower: true, isLocked: false))
        ..cast();
      steps();
      expect(steps(), resting);
    });

    group('his hats', () {
      final christmas = DateTime(2026, 12, 25, 9);
      final later = DateTime(2026, 12, 27, 9);
      const PipHatWishes wishes = (
        usual: PipHat.fez,
        changed: null,
        rotation: defaultPipHatRotation,
        birthday: null,
        holidays: true,
      );

      test('should be those of the day', () {
        expect(pip.wish(wishes, later), PipHat.fez);
        expect(pip.isHatDue(later, isSeen: false), isFalse);
        expect(pip.isHatDue(DateTime(2027), isSeen: false), isTrue);
        expect(pip.nextHat, PipHat.newyear);
      });

      test('should stay before he knows the wishes', () {
        pip.assistantOpens(later);

        expect(pip.isHatDue(later, isSeen: false), isFalse);
      });

      test('should be the cake on the birthday', () {
        const birthday = (
          usual: PipHat.fez,
          changed: null,
          rotation: defaultPipHatRotation,
          birthday: (month: 12, day: 25),
          holidays: true,
        );

        expect(pip.wish(birthday, christmas), PipHat.cake);
      });

      test('should go back to the usual one without storing it', () {
        pip
          ..wear(pip.wish(wishes, christmas))
          ..isHatDue(later, isSeen: false);
        expect(pip.hat, PipHat.santa);

        expect(pip.changeHat(isSeen: false), isNull);

        expect(pip.hat, PipHat.fez);
        expect(pip.isHatDue(later, isSeen: false), isFalse);
      });

      test('should rotate to one that the user allows', () {
        final rotating = (
          usual: PipHat.fez,
          changed: later,
          rotation: (
            every: const Duration(minutes: 10),
            leftOut: {...PipHat.values}
              ..removeAll([PipHat.none, PipHat.fez, PipHat.crown]),
          ),
          birthday: null,
          holidays: false,
        );
        pip.wear(pip.wish(rotating, later));
        final soon = later.add(const Duration(minutes: 9));
        final due = later.add(const Duration(minutes: 10));

        expect(pip.isHatDue(soon, isSeen: false), isFalse);
        expect(pip.isHatDue(due, isSeen: false), isTrue);
        expect(pip.nextHat, PipHat.crown);
        expect(pip.changeHat(isSeen: false), PipHat.crown);
        expect(pip.hat, PipHat.crown);
        expect(pip.isHatDue(due, isSeen: false), isFalse);
      });
    });

    test('should be gone after he popped away', () {
      pip.pop(PipPop.away);
      expect(pip.isLeaving, isTrue);

      pip.pop(null);

      expect(pip.isLeaving, isFalse);
    });
  });
}
