import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/live/domain/quick_look.dart';
import 'package:apollo/live/domain/screen_reader.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeScreenReader implements ScreenReader {
  final notes = <int, Completer<String?>>{};
  final questions = <(String, int)>[];
  Future<String?> Function() reply = () async => null;

  @override
  Future<String?> describe(Uint8List jpeg) =>
      (notes[jpeg.single] = Completer()).future;

  @override
  Future<String?> answer(String question, Uint8List jpeg) {
    questions.add((question, jpeg.single));
    return reply();
  }
}

Uint8List _picture(int number) => Uint8List.fromList([number]);

void main() {
  late _FakeScreenReader reader;
  late QuickLook look;

  setUp(() {
    reader = _FakeScreenReader();
    look = QuickLook(reader);
  });

  group('A note on the screen', () {
    test('should describe the newest picture', () async {
      final note = look.describe(_picture(1));
      reader.notes[1]!.complete('A chat with Nadia.');

      expect(await note, const NoteTaken('A chat with Nadia.'));
    });

    test('should drop the note on a picture that was replaced', () async {
      final older = look.describe(_picture(1));
      final newer = look.describe(_picture(2));
      reader.notes[2]!.complete('Settings.');
      reader.notes[1]!.complete('A chat with Nadia.');

      expect(await Future.wait([older, newer]), [
        const NoNote(),
        const NoteTaken('Settings.'),
      ]);
    });

    test('should drop the note once the screen has changed again', () async {
      final note = look.describe(_picture(1));
      look.forgetPictures();
      reader.notes[1]!.complete('A chat with Nadia.');

      expect(await note, const NoNote());
    });

    test('should only read the newest picture while others are read', () async {
      final notes = [
        for (final number in [1, 2, 3, 4]) look.describe(_picture(number)),
      ];
      expect(reader.notes.keys, [1, 2]);

      reader.notes[1]!.complete('One.');
      await pumpEventQueue();
      reader.notes[4]!.complete('Four.');
      reader.notes[2]!.complete('Two.');

      expect(await Future.wait(notes), [
        const NoNote(),
        const NoNote(),
        const NoNote(),
        const NoteTaken('Four.'),
      ]);
      expect(reader.notes.keys, [1, 2, 4]);
    });

    test('should say when there is nothing to tell', () async {
      final note = look.describe(_picture(1));
      reader.notes[1]!.complete(null);

      expect(await note, const NoNote());
    });

    for (final problem in LookProblem.values) {
      test('should say that a look failed as ${problem.name}', () async {
        final note = look.describe(_picture(1));
        look.forgetPictures();
        reader.notes[1]!.completeError(LookFailure(problem));

        expect(await note, NoNote(problem: problem));
      });
    }

    test('should go on after a slow look', () async {
      look = QuickLook(reader, patience: const Duration(milliseconds: 200));
      expect(
        await look.describe(_picture(1)),
        const NoNote(problem: LookProblem.tooSlow),
      );

      final next = look.describe(_picture(2));
      reader.notes[2]!.complete('Settings.');

      expect(await next, const NoteTaken('Settings.'));
    });
  });

  group('A question about the screen', () {
    test('should be answered from the picture', () async {
      reader.reply = () async => 'At 14:31.';

      expect(
        await look.answer('When does it leave?', _picture(1)),
        const SeenOnScreen('At 14:31.'),
      );
      expect(reader.questions, [('When does it leave?', 1)]);
    });

    test('should be answered even if the screen has changed since', () async {
      final reply = Completer<String?>();
      reader.reply = () => reply.future;
      final answer = look.answer('When does it leave?', _picture(1));
      look.forgetPictures();
      reply.complete('At 14:31.');

      expect(await answer, const SeenOnScreen('At 14:31.'));
    });

    test('should go to Hermes when it is not one for the picture', () async {
      expect(await look.answer('Call her.', _picture(1)), const ForHermes());
    });

    test('should go to Hermes with the reason why the look failed', () async {
      reader.reply = () async => throw const LookFailure(LookProblem.usedUp);

      expect(
        await look.answer('When does it leave?', _picture(1)),
        const ForHermes(problem: LookProblem.usedUp),
      );
    });

    test('should go to Hermes when nothing comes back', () async {
      look = QuickLook(reader, patience: Duration.zero);
      reader.reply = () => Completer<String?>().future;

      expect(
        await look.answer('When does it leave?', _picture(1)),
        const ForHermes(problem: LookProblem.tooSlow),
      );
    });
  });
}
