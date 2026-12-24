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

  /// In the order of the news.
  late final List<String> ownWords = longWordsOf(_comparedText)
      .difference(longWordsOf(news.request ?? ''))
      .toList();

  final _heard = <String>{};
  int _heardLength = 0;
  final _usedReasons = <TellingReason>{};
  late Telling lastTelling;
  double _shareBeforeTelling = 0;

  bool isWithdrawn = false;

  /// Whether the user interrupted the last telling after it had begun.
  bool isPartlyHeard = false;
  NewsOutcome? outcome;

  /// Whether the user interrupted any telling after it had begun.
  bool get wasInterrupted =>
      isPartlyHeard || _usedReasons.contains(TellingReason.wasCutOff);

  /// The user has heard the start, so any interruption counts from here on,
  /// even before the voice gets to the news.
  bool get isBeingFinished => lastTelling.reason == TellingReason.wasCutOff;

  bool get isSummary => news.text.length > _rules.longestToldInFull;

  /// Null when it went as often as it may, which is once for each reason. After
  /// "hold on", the voice sometimes doesn't finish until it is told that the
  /// user hasn't heard it. A second interruption means the user doesn't want
  /// it now. When the voice went on, or had nothing to add to all the words of
  /// the news, asking again would only repeat them.
  TellingReason? get nextReason {
    if (isWithdrawn) return null;
    if (isBeingFinished) {
      final wentOn = (shareHeard ?? 0) > _shareBeforeTelling;
      if (wentOn || isHeardWithoutGap) return null;
    }
    final reason = isPartlyHeard
        ? TellingReason.wasCutOff
        : TellingReason.wasSkipped;
    return _usedReasons.contains(reason) ? null : reason;
  }

  String get _comparedText {
    final text = news.text;
    if (text.length <= _rules.longestCompared) return text;
    final half = _rules.longestCompared ~/ 2;
    return '${text.substring(0, half)} ${text.substring(text.length - half)}';
  }

  Telling tell(TellingReason reason) {
    _usedReasons.add(reason);
    isPartlyHeard = false;
    _shareBeforeTelling = shareHeard ?? 0;
    return lastTelling = Telling(
      kind: news.kind,
      text: news.text,
      request: news.request,
      reason: reason,
      isSummary: isSummary,
    );
  }

  void hear(Set<String> words, {required int length}) {
    _heard.addAll(words);
    if (shareIn(words) != 0) _heardLength += length;
  }

  bool get isHeardInFullLength =>
      _heardLength >= news.text.length * _rules.toldLength;

  double? get shareHeard => shareIn(_heard);

  /// Other words can replace one of the news. Two in a row are missing when the
  /// voice left out a fact, such as the one it was interrupted at.
  bool get isHeardWithoutGap {
    if ((shareHeard ?? 0) < _rules.toldShare) return false;
    var wasLastHeard = true;
    for (final word in ownWords) {
      final isHeard = _isIn(_heard, word);
      if (!isHeard && !wasLastHeard) return false;
      wasLastHeard = isHeard;
    }
    return true;
  }

  /// Null when the news has too few words to recognize it by.
  double? shareIn(Set<String> words) {
    if (ownWords.length < _rules.fewestOwnWords) return null;
    final expected = isSummary
        ? math.min(ownWords.length, _rules.longWordsInSummary)
        : ownWords.length;
    final count = ownWords.where((word) => _isIn(words, word)).length;
    return math.min(1, count / expected);
  }

  /// "Six minutes on foot" can become "a six-minute walk".
  bool _isIn(Set<String> words, String word) =>
      words.contains(word) ||
      words.any((other) => other.startsWith(word) || word.startsWith(other));
}
