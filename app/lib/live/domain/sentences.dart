import 'dart:convert';

import 'package:characters/characters.dart';

const _sentenceEnd = r'''[\p{Sentence_Terminal}…][\p{Pe}\p{Pf}"']*''';

final _finalSentenceEnd = RegExp('$_sentenceEnd\\s*\$', unicode: true);
final _trailingOff = RegExp(
  r'''(\.\.|…)[\p{Pe}\p{Pf}"']*\s*$''',
  unicode: true,
);
final _betweenSentences = RegExp(
  '$_sentenceEnd(?=\\s)|[。！？]\\p{Pe}*|\\n',
  unicode: true,
);
final _betweenWords = RegExp(r'(?=\s)');

int bytesOf(String text) => utf8.encode(text).length;

bool endsWithSentence(String text) =>
    _finalSentenceEnd.hasMatch(text) && !_trailingOff.hasMatch(text);

/// Parts of at most `maxBytes` in UTF-8, without the spaces between them. Only
/// a word that is too long by itself is split.
List<String> splitBetweenSentences(String text, {required int maxBytes}) {
  final parts = <String>[];
  var rest = text.trim();
  while (rest.isNotEmpty) {
    final end = _partEnd(rest, maxBytes);
    parts.add(rest.substring(0, end).trimRight());
    rest = rest.substring(end).trimLeft();
  }
  return parts;
}

int _partEnd(String text, int maxBytes) {
  final limit = _fittingLength(text.characters, maxBytes);
  if (limit == text.length) return limit;
  if (limit == 0) {
    return _fittingLength(text.runes.map(String.fromCharCode), maxBytes);
  }
  return _lastEndWithin(limit, _betweenSentences, text) ??
      _lastEndWithin(limit, _betweenWords, text) ??
      limit;
}

int _fittingLength(Iterable<String> characters, int maxBytes) {
  var bytes = 0;
  var length = 0;
  for (final character in characters) {
    bytes += bytesOf(character);
    if (bytes > maxBytes) break;
    length += character.length;
  }
  return length;
}

int? _lastEndWithin(int limit, RegExp boundary, String text) {
  int? last;
  for (final match in boundary.allMatches(text)) {
    if (match.end > limit) break;
    last = match.end;
  }
  return last;
}
