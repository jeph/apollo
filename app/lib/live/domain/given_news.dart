import 'dart:math' as math;

import 'package:apollo/live/domain/delivery_rules.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/telling.dart';

final _longWord = RegExp(r'[\p{L}\p{M}]{4,}', unicode: true);

/// The words that show what a text is about. Numbers are left out, because the
/// voice may say "eight fifteen" for 8:15.
Set<String> longWordsOf(String text) => {
  for (final match in _longWord.allMatches(text.toLowerCase())) match[0]!,
};

/// News the voice got to tell, and how much of it the user has heard.
final class GivenNews {
  new(this.news, this._rules);

  final News news;
  final DeliveryRules _rules;

  late final String _text = String.fromCharCodes(
    news.text.runes.take(_rules.longestGiven),
  );

  /// Without the words of the request, which also fit "I'm still looking".
  late final Set<String> _words = () {
    final all = longWordsOf(_text);
    final own = all.difference(longWordsOf(news.request ?? ''));
    return own.isEmpty ? all : own;
  }();

  final _heard = <String>{};
  TellingReason _reason = TellingReason.isNew;
  int _tellings = 0;

  bool isWithdrawn = false;
  bool isPartlyHeard = false;
  NewsOutcome? outcome;

  bool get isSummary => news.text.length > _rules.longestToldInFull;

  /// Null when it went as often as it may. Something interrupted is finished
  /// once: the user heard its start, and the voice may have had only the end
  /// left to say. A second interruption means the user doesn't want it now.
  TellingReason? get nextReason {
    if (isWithdrawn || _reason == TellingReason.wasCutOff) return null;
    if (isPartlyHeard) return TellingReason.wasCutOff;
    return _tellings < _rules.maxTellings ? TellingReason.wasSkipped : null;
  }

  Telling tell(TellingReason reason) {
    _reason = reason;
    _tellings++;
    return Telling(
      kind: news.kind,
      text: _text,
      request: news.request,
      reason: reason,
      isSummary: isSummary,
      isShortened: _text.length < news.text.length,
    );
  }

  void hear(Set<String> words) => _heard.addAll(words);

  double? get shareHeard => shareIn(_heard);

  /// Null when the news has no words to recognize it by.
  double? shareIn(Set<String> words) {
    if (_words.isEmpty) return null;
    final expected = isSummary
        ? math.min(_words.length, _rules.longWordsInSummary)
        : _words.length;
    return math.min(1, _words.where(words.contains).length / expected);
  }
}
