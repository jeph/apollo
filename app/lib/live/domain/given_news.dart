import 'dart:math' as math;

import 'package:apollo/live/domain/delivery_rules.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/telling.dart';
import 'package:apollo/live/domain/telling_judge.dart';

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
final class GivenNews(final News news) {
  /// In the order of the news.
  late final List<String> ownWords = longWordsOf(excerpt)
      .difference(longWordsOf(news.request ?? ''))
      .toList();

  final _heard = <String>{};
  final _said = <String, SaidLine>{};
  int _judgements = 0;
  final _usedReasons = <TellingReason>{};
  late Telling lastTelling;
  bool _hasGoneOn = false;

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

  bool get isSummary => news.text.length > DeliveryRules.longestToldInFull;

  /// How long the voice may be silent before it counts as skipped.
  Duration get skippedAfter {
    if (!isSummary || lastTelling.reason != TellingReason.isNew) {
      return DeliveryRules.skippedAfter;
    }
    final readingTime =
        DeliveryRules.readingTimePerCharacter * news.text.length;
    return DeliveryRules.skippedAfter +
        (readingTime < DeliveryRules.longestReadingTime
            ? readingTime
            : DeliveryRules.longestReadingTime);
  }

  /// Null when it went as often as it may, which is once for each reason. After
  /// "hold on", the voice sometimes doesn't finish until it is told that the
  /// user hasn't heard it. A second interruption means the user doesn't want
  /// it now. When the voice went on, or had told most of it before, asking
  /// again would only repeat it.
  TellingReason? get nextReason {
    if (isWithdrawn) return null;
    final isMostlyHeard = (shareHeard ?? 0) >= DeliveryRules.toldShare;
    if (isBeingFinished && (_hasGoneOn || isMostlyHeard)) return null;
    final reason = isPartlyHeard
        ? TellingReason.wasCutOff
        : TellingReason.wasSkipped;
    return _usedReasons.contains(reason) ? null : reason;
  }

  /// All of it, or only the beginning and the end when it is very long.
  late final String excerpt = _excerptOf(news.text);

  /// What the user asked for, and everything both have said since the voice got
  /// the news. The voice needn't repeat what the user knows, such as the day.
  List<SaidLine> get said => [
    if (news.request case final request?)
      (isUser: true, text: request, isCutOff: false),
    for (final line in _said.values)
      if (line.text.isNotEmpty) line,
  ];

  void record(String turnId, SaidLine line) => _said[turnId] = line;

  /// Returns false when it was judged often enough. Approvals have no text that
  /// could be missing.
  bool startJudgement() {
    if (isWithdrawn || excerpt.isEmpty) return false;
    return ++_judgements <= DeliveryRules.mostJudgements;
  }

  String _excerptOf(String text) {
    final characters = text.runes;
    if (characters.length <= DeliveryRules.longestExcerpt) return text;
    const half = DeliveryRules.longestExcerpt ~/ 2;
    final start = String.fromCharCodes(characters.take(half));
    final end = String.fromCharCodes(characters.skip(characters.length - half));
    return '$start $end';
  }

  Telling tell(TellingReason reason) {
    _usedReasons.add(reason);
    isPartlyHeard = false;
    _hasGoneOn = false;
    return lastTelling = Telling(
      kind: news.kind,
      text: news.text,
      request: news.request,
      reason: reason,
      isSummary: isSummary,
    );
  }

  void hear(Set<String> words) {
    final shareBefore = shareHeard;
    _heard.addAll(words);
    if (shareBefore == null || shareHeard! > shareBefore) _hasGoneOn = true;
  }

  double? get shareHeard => shareIn(_heard);

  /// Null when the news has too few words to recognize it by.
  double? shareIn(Set<String> words) {
    if (ownWords.length < DeliveryRules.fewestOwnWords) return null;
    final expected = isSummary
        ? math.min(ownWords.length, DeliveryRules.longWordsInSummary)
        : ownWords.length;
    return math.min(1, countIn(words) / expected);
  }

  /// Whether a turn with these words can have been about it at all.
  bool couldBeToldBy(Set<String> words) =>
      (shareIn(words) ?? 0) >=
      (isSummary
          ? DeliveryRules.toldShareOfSummary
          : DeliveryRules.toldShareInSilence);

  int countIn(Set<String> words) =>
      ownWords.where((word) => _isIn(words, word)).length;

  /// "Six minutes on foot" can become "a six-minute walk".
  bool _isIn(Set<String> words, String word) =>
      words.contains(word) ||
      words.any((other) => other.startsWith(word) || word.startsWith(other));
}
