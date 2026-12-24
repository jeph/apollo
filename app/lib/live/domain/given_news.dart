import 'dart:math' as math;

import 'package:apollo/live/domain/delivery_rules.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/telling.dart';

final _longWord = RegExp(
  r'(?:(?![\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}'
  r'\p{Script=Thai}\p{Script=Lao}\p{Script=Khmer}\p{Script=Myanmar}])'
  r'[\p{L}\p{M}]){4,}',
  unicode: true,
);

/// The words that show what a text is about. Numbers are left out, because the
/// voice may say "eight fifteen" for 8:15, and so are scripts that don't put
/// spaces between words.
Set<String> longWordsOf(String text) => {
  for (final match in _longWord.allMatches(text.toLowerCase())) match[0]!,
};

/// News the voice got to tell, and how much of it the user has heard.
final class GivenNews {
  new(this.news, this._rules);

  final News news;
  final DeliveryRules _rules;

  late final Set<String> _ownWords = longWordsOf(_comparedText)
      .difference(longWordsOf(news.request ?? ''));

  final _heard = <String>{};
  late Telling lastTelling;
  int _tellings = 0;

  bool isWithdrawn = false;
  bool isPartlyHeard = false;
  NewsOutcome? outcome;

  bool get isSummary => news.text.length > _rules.longestToldInFull;

  /// Null when it went as often as it may. Something interrupted is finished
  /// once: the user heard its start, and the voice may have had only the end
  /// left to say. A second interruption means the user doesn't want it now.
  TellingReason? get nextReason {
    final wasFinishing = lastTelling.reason == TellingReason.wasCutOff;
    if (isWithdrawn || wasFinishing) return null;
    if (isPartlyHeard) return TellingReason.wasCutOff;
    return _tellings < _rules.maxTellings ? TellingReason.wasSkipped : null;
  }

  String get _comparedText {
    final text = news.text;
    if (text.length <= _rules.longestCompared) return text;
    final half = _rules.longestCompared ~/ 2;
    return '${text.substring(0, half)} ${text.substring(text.length - half)}';
  }

  Telling tell(TellingReason reason) {
    _tellings++;
    return lastTelling = Telling(
      kind: news.kind,
      text: news.text,
      request: news.request,
      reason: reason,
      isSummary: isSummary,
    );
  }

  void hear(Set<String> words) => _heard.addAll(words);

  double? get shareHeard => shareIn(_heard);

  /// Null when the news has too few words to recognize it by.
  double? shareIn(Set<String> words) {
    if (_ownWords.length < _rules.fewestOwnWords) return null;
    final expected = isSummary
        ? math.min(_ownWords.length, _rules.longWordsInSummary)
        : _ownWords.length;
    return math.min(1, _ownWords.where(words.contains).length / expected);
  }
}
