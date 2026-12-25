import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/live/domain/screen_reader.dart';
import 'package:meta/meta.dart';

/// Longer than the plugin gives the model, so that its own answer comes first.
const lookPatience = Duration(seconds: 10);
const _longestNote = Duration(seconds: 17);

/// The model reads two pictures at once. While the screen changes quickly, only
/// the newest of the others is read.
const _maxNotesAtOnce = 2;

@immutable
sealed class const ScreenNote();

final class const NoteTaken(final String text) extends ScreenNote {
  @override
  bool operator ==(Object other) => other is NoteTaken && text == other.text;

  @override
  int get hashCode => text.hashCode;
}

/// `problem` says why the look failed. It is null when there is nothing to
/// tell, or when the picture went out of date meanwhile.
final class const NoNote({final LookProblem? problem}) extends ScreenNote {
  @override
  bool operator ==(Object other) => other is NoNote && problem == other.problem;

  @override
  int get hashCode => problem.hashCode;
}

@immutable
sealed class const LookAnswer();

final class const SeenOnScreen(final String text) extends LookAnswer {
  @override
  bool operator ==(Object other) => other is SeenOnScreen && text == other.text;

  @override
  int get hashCode => text.hashCode;
}

/// Hermes has to answer. `problem` says why the look failed, and is null when
/// it worked.
final class const ForHermes({final LookProblem? problem}) extends LookAnswer {
  @override
  bool operator ==(Object other) =>
      other is ForHermes && problem == other.problem;

  @override
  int get hashCode => problem.hashCode;
}

/// The user didn't want to show the screen, so Hermes isn't asked either.
final class const NotShown() extends LookAnswer;

/// Turns pictures of the shared screen into notes and answers for the voice.
final class QuickLook(
  final ScreenReader _reader, {
  final Duration _notePatience = _longestNote,
  final Duration _patience = lookPatience,
}) {
  final _running = <Future<void>>{};
  int _newest = 0;

  /// What is on the screen now.
  Future<ScreenNote> describe(Uint8List jpeg) async {
    final number = ++_newest;
    while (_running.length >= _maxNotesAtOnce) {
      await Future.any(_running);
      if (number != _newest) return const NoNote();
    }
    final ended = Completer<void>();
    _running.add(ended.future);
    try {
      final text = await _inTime(_reader.describe(jpeg), _notePatience);
      return text == null || number != _newest
          ? const NoNote()
          : NoteTaken(text);
    } on LookFailure catch (failure) {
      return NoNote(problem: failure.problem);
    } finally {
      _running.remove(ended.future);
      ended.complete();
    }
  }

  /// The screen has changed or is no longer shared, so notes on earlier
  /// pictures are no longer true.
  void forgetPictures() => _newest++;

  Future<LookAnswer> answer(String question, Uint8List jpeg) async {
    try {
      final text = await _inTime(_reader.answer(question, jpeg), _patience);
      return text == null ? const ForHermes() : SeenOnScreen(text);
    } on LookFailure catch (failure) {
      return ForHermes(problem: failure.problem);
    }
  }

  Future<String?> _inTime(Future<String?> look, Duration patience) =>
      look.timeout(
        patience,
        onTimeout: () => throw const LookFailure(LookProblem.unavailable),
      );
}
