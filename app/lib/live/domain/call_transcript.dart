import 'package:apollo/live/domain/plain_words.dart';

const _maxLength = 1000;
const _maxLineLength = 500;
final _endsInWord = RegExp(r'[\p{L}\p{M}\p{N}]$', unicode: true);

/// What the user wants from Hermes, in everything they said since they last
/// wanted something.
typedef SpokenRequest = ({
  String text,

  /// The conversation that led to it, one line per turn. Null when the voice
  /// said nothing in it.
  String? context,

  /// What the user said since Hermes last asked something, one text per turn.
  List<String> sinceQuestion,
});

/// What both said in the call since the last request. A hand-off holds only the
/// user's last words, and after a question from the voice, that is just "Yes".
final class CallTranscript {
  final _turns = <_SpokenTurn>[];
  int _questionStart = 0;

  bool get isUserLast =>
      _turns.where((turn) => _hasWords(turn.text)).lastOrNull?.isUser ?? false;

  bool get hasNewUserWords =>
      _turns.any((turn) => turn.isUser && _hasWords(turn.rest));

  /// [text] is everything said in that turn so far.
  void add({
    required String turnId,
    required String text,
    required bool isUser,
  }) {
    final known = _turns.where((turn) => turn.id == turnId).firstOrNull;
    if (known == null) {
      _turns.add(_SpokenTurn(turnId, text, isUser: isUser));
    } else {
      known.text = text;
    }
  }

  /// Nothing the user said before this can be an answer.
  void onQuestion() => _questionStart = _turns.length;

  SpokenRequest take(String handedOver) {
    final said = [
      for (final (index, turn) in _turns.indexed)
        if (turn.isUser && _hasWords(turn.rest))
          (index: index, text: turn.rest),
    ];
    if (!_contains(said.map((turn) => turn.text).join(' '), handedOver)) {
      var index = _turns.length;
      while (said.isNotEmpty && _contains(handedOver, said.last.text)) {
        index = said.removeLast().index;
      }
      said.add((index: index, text: handedOver.trim()));
    }
    final request = (
      text: _newest([for (final turn in said) turn.text])
          .reduce((before, next) => '${_asSentence(before)} $next'),
      context: _contextBefore(said.last.index),
      sinceQuestion: [
        for (final turn in said)
          if (turn.index >= _questionStart) turn.text,
      ],
    );
    drop();
    return request;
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

  String? _contextBefore(int end) {
    final before = [
      for (final turn in _turns.take(end))
        if (_hasWords(turn.rest)) turn,
    ];
    if (before.every((turn) => turn.isUser)) return null;
    return _newest([
      for (final turn in before)
        '${turn.isUser ? 'User' : 'Voice'}: ${_ending(turn.rest)}',
    ]).join('\n');
  }
}

final class _SpokenTurn {
  new(this.id, this.text, {required this.isUser});

  final String id;
  final bool isUser;
  String text;

  /// The part that belongs to an earlier request.
  String taken = '';

  String get rest =>
      text.startsWith(taken) ? text.substring(taken.length).trim() : '';
}

bool _hasWords(String text) => plainWords(text).isNotEmpty;

bool _contains(String text, String part) =>
    ' ${plainWords(text)} '.contains(' ${plainWords(part)} ');

String _asSentence(String text) => _endsInWord.hasMatch(text) ? '$text.' : text;

/// The last text always stays.
List<String> _newest(List<String> texts) {
  var start = texts.length - 1;
  var length = texts[start].length;
  while (start > 0 && length + texts[start - 1].length <= _maxLength) {
    start--;
    length += texts[start].length;
  }
  return texts.sublist(start);
}

String _ending(String text) {
  if (text.length <= _maxLineLength) return text;
  final start = text.indexOf(' ', text.length - _maxLineLength);
  return start < 0 ? text : '…${text.substring(start + 1)}';
}
