import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/live/domain/plain_words.dart';
import 'package:apollo/live/domain/sentences.dart';

const _maxTextLength = 1000;

// Hermes refuses a request with more or longer turns.
const _maxTurns = 10;
const _maxTurnLength = 400;
const _maxLines = 100;
const _maxLineLength = 1000;

final _blanks = RegExp(r'[\s\p{Cc}]+', unicode: true);

/// The rest of a word or character that was cut in two.
final _cutOff = RegExp(r'^(?:\S{0,40} |[\uDC00-\uDFFF])');
final _endsInWord = RegExp(r'[\p{L}\p{M}\p{N}]$', unicode: true);

final _questionMark = RegExp('[?？؟]');
final _endsInQuestion = RegExp(
  r'''[?？؟][\p{Pe}\p{Pf}"']*\s*$''',
  unicode: true,
);

/// What the user wants from Hermes, in everything they said since they last
/// wanted something or the voice answered a question itself.
typedef SpokenRequest = ({
  String text,

  /// The end of it that the voice hasn't responded to. An earlier question
  /// would keep the screen from being the whole answer.
  String latest,

  /// The conversation that led to it. Empty when the voice said nothing in it.
  List<SpokenTurn> context,

  /// What the user said since Hermes last asked something, one text per turn.
  List<String> sinceQuestion,

  /// What the chat shows of the call since the last request, up to this one.
  List<SpokenLine> lines,
});

List<SpokenLine> newestLines(List<SpokenLine> lines) =>
    lines.length > _maxLines ? lines.sublist(lines.length - _maxLines) : lines;

SpokenLine spokenLine(
  String text, {
  required bool isUser,
  bool isRequest = false,
}) =>
    (isUser: isUser, isRequest: isRequest, text: _ending(text, _maxLineLength));

/// What both said in the call since the last request. A hand-off holds only the
/// user's last words, and after a question from the voice, that is just "Yes".
final class CallTranscript() {
  final _turns = <_Turn>[];
  int _questionStart = 0;
  String _takenWords = '';

  bool get isUserLast =>
      _turns.where((turn) => _hasWords(turn.text)).lastOrNull?.isUser ?? false;

  bool get hasNewUserWords =>
      _turns.any((turn) => turn.isUser && _hasWords(turn.rest));

  /// The voice sometimes hands the same words over again by itself, for example
  /// when the screen changes while the user is silent.
  bool wasTaken(String handedOver) =>
      !hasNewUserWords && containsWords(_takenWords, handedOver);

  /// Null when they belong to an earlier request.
  String? get lastUserWords => _turns
      .where((turn) => turn.isUser && _hasWords(turn.rest))
      .lastOrNull
      ?.rest;

  /// [text] is everything said in that turn so far. With [isTellingNews], the
  /// new part and what follows it are in the chat already.
  void add({
    required String turnId,
    required String text,
    required bool isUser,
    bool isTellingNews = false,
  }) {
    var turn = _turns.where((turn) => turn.id == turnId).firstOrNull;
    if (turn == null) {
      turn = _Turn(turnId, isUser: isUser);
      _turns.add(turn);
    }
    turn.text = text;
    if (isTellingNews) turn.hasNews = true;
    if (!turn.hasNews) turn.ownText = text;
  }

  /// Nothing the user said before this can be an answer.
  void onQuestion() => _questionStart = _turns.length;

  SpokenRequest take(String handedOver) {
    final said = [
      for (final (index, turn) in _turns.indexed)
        if (turn.isUser && _hasWords(turn.rest))
          (index: index, text: turn.rest),
    ];
    if (!containsWords(said.map((turn) => turn.text).join(' '), handedOver)) {
      var index = _turns.length;
      while (said.isNotEmpty && containsWords(handedOver, said.last.text)) {
        index = said.removeLast().index;
      }
      said.add((index: index, text: _onOneLine(handedOver)));
    }
    String join(int start) => _newest([
      for (final turn in said)
        if (turn.index >= start) turn.text,
    ]).reduce((before, next) => '${_asSentence(before)} $next');
    final end = said.last.index;
    final latestStart = _startAfterResponse(end, onlyToQuestions: false);
    final request = (
      text: join(_startAfterResponse(end, onlyToQuestions: true)),
      latest: join(latestStart),
      context: _contextBefore(end),
      sinceQuestion: [
        for (final turn in said)
          if (turn.index >= _questionStart) turn.text,
      ],
      lines: [
        ..._linesBefore(end, requestStart: latestStart),
        spokenLine(said.last.text, isUser: true, isRequest: true),
      ],
    );
    _takenWords = '${request.text} $handedOver';
    drop();
    return request;
  }

  /// What the chat could show of the call since the last request.
  List<SpokenLine> get rest => _linesBefore(_turns.length);

  /// Takes [rest], and what Hermes needs to know of it.
  SpokenBefore takeRest() {
    final taken = (context: _contextBefore(_turns.length), lines: rest);
    drop();
    return taken;
  }

  /// What the voice says without a word from the user before it belongs to the
  /// last request, such as "On it."
  List<SpokenLine> _linesBefore(int end, {int? requestStart}) {
    final lines = <SpokenLine>[];
    for (final (index, turn) in _turns.take(end).indexed) {
      final text = turn.ownRest;
      if (!_hasWords(text) || !turn.isUser && lines.isEmpty) continue;
      lines.add(
        spokenLine(
          text,
          isUser: turn.isUser,
          isRequest:
              turn.isUser && requestStart != null && index >= requestStart,
        ),
      );
    }
    return lines;
  }

  /// Keeps the latest turns, because they can still go on.
  void drop() {
    for (final turn in _turns) {
      turn.taken = turn.text;
    }
    while (_turns.length > 2) {
      _turns.removeAt(0);
      _questionStart--;
    }
  }

  /// The transcript often lacks a question mark, and the voice may still wait
  /// for the rest after a statement. Neither a question from the voice nor
  /// words it could not finish settle anything.
  int _startAfterResponse(int end, {required bool onlyToQuestions}) {
    var start = end;
    while (start > 0) {
      final lastUser = _turns.lastIndexWhere((turn) => turn.isUser, start - 1);
      final response = _wordsIn(lastUser + 1, start);
      final isDone =
          endsWithSentence(response) && !response.contains(_questionMark);
      final answers =
          !onlyToQuestions ||
          lastUser >= 0 && _endsInQuestion.hasMatch(_turns[lastUser].rest);
      if (isDone && answers) return start;
      start = lastUser;
    }
    return 0;
  }

  String _wordsIn(int start, int end) =>
      _turns.sublist(start, end).map((turn) => turn.rest).join(' ').trim();

  List<SpokenTurn> _contextBefore(int end) {
    final before = [
      for (final turn in _turns.take(end))
        if (_hasWords(turn.rest))
          (isUser: turn.isUser, text: _ending(turn.rest, _maxTurnLength)),
    ];
    if (before.every((turn) => turn.isUser)) return const [];
    final tooMany = before.length - _maxTurns;
    return tooMany > 0 ? before.sublist(tooMany) : before;
  }
}

final class _Turn(final String id, {required final bool isUser}) {
  String text = '';

  /// Without news from Hermes, which can only be at the end of it.
  String ownText = '';
  bool hasNews = false;

  /// The part that belongs to an earlier request.
  String taken = '';

  String get rest => _restOf(text);
  String get ownRest => _restOf(ownText);

  String _restOf(String said) =>
      said.startsWith(taken) ? _onOneLine(said.substring(taken.length)) : '';
}

/// A line break could make the rest of a turn look like another one.
String _onOneLine(String text) => text.replaceAll(_blanks, ' ').trim();

bool _hasWords(String text) => plainWords(text).isNotEmpty;

String _asSentence(String text) => _endsInWord.hasMatch(text) ? '$text.' : text;

/// The last text always stays.
List<String> _newest(List<String> texts) {
  var start = texts.length - 1;
  var length = texts[start].length;
  while (start > 0 && length + texts[start - 1].length <= _maxTextLength) {
    start--;
    length += texts[start].length;
  }
  return texts.sublist(start);
}

String _ending(String text, int maxLength) {
  if (text.length <= maxLength) return text;
  final ending = text.substring(text.length - maxLength + 1);
  return '…${ending.replaceFirst(_cutOff, '')}';
}
