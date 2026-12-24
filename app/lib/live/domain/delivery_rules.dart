/// Chosen after real calls on 2026-12-24, unless noted otherwise.
final class DeliveryRules {
  const new({
    this.gap = const Duration(milliseconds: 700),
    this.answerPause = const Duration(seconds: 3),
    this.retryPause = const Duration(seconds: 3),
    this.skippedAfter = const Duration(seconds: 6),
    this.toldShare = 0.6,
    this.toldShareOfSummary = 0.25,
    this.toldShareInSilence = 0.15,
    this.toldLength = 0.8,
    this.longWordsInSummary = 20,
    this.fewestOwnWords = 2,
    this.longestToldInFull = 300,
    this.longestCompared = 4000,
    this.soundLevel = 0.02,
    this.longestSoundWithoutWords = const Duration(seconds: 3),
  });

  /// How long nobody may talk before the voice gets something to tell.
  final Duration gap;

  /// The same after the user's words, because the voice may still answer them.
  final Duration answerPause;

  /// The same before the voice is asked again, after the user interrupted it or
  /// it talked about something else.
  final Duration retryPause;

  /// In silence, the voice starts to tell a result within 2 seconds or not at
  /// all.
  final Duration skippedAfter;

  /// How much of the news must be recognized in what the voice said, so that it
  /// told the news whatever else it said.
  final double toldShare;
  final double toldShareOfSummary;

  /// Enough when the user was silent and no other news fits better. A telling
  /// in other words had 0.33, and one that confused two results had 0.07.
  final double toldShareInSilence;

  /// How long a telling must be, compared with the news, when the user spoke
  /// before or during it. Almost all complete ones had 0.84 or more. Those
  /// cut off with all the words to recognize had up to 0.79.
  final double toldLength;

  /// However long the result is, a summary has only about this many words to
  /// recognize it by.
  final int longWordsInSummary;

  /// With fewer words that aren't in the request too, news can't be told apart
  /// from "I'm still looking".
  final int fewestOwnWords;

  /// In characters. The voice reads about 15 of them in a second.
  final int longestToldInFull;

  /// In characters. Every talk shares some words with a very long result, so
  /// only its beginning and end count. Not measured.
  final int longestCompared;

  /// From 0 to 1. Not measured on a phone.
  final double soundLevel;

  /// Sound without recognized words is noise after this. Words arrive up to
  /// 1.5 seconds late.
  final Duration longestSoundWithoutWords;
}
