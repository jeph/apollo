/// Chosen after real calls on 2026-12-24, unless noted otherwise.
final class DeliveryRules {
  const new({
    this.gap = const Duration(milliseconds: 700),
    this.answerPause = const Duration(seconds: 3),
    this.cutOffPause = const Duration(seconds: 3),
    this.skippedAfter = const Duration(seconds: 6),
    this.maxTellings = 2,
    this.toldShare = 0.6,
    this.toldShareOfSummary = 0.25,
    this.toldShareInSilence = 0.15,
    this.longWordsInSummary = 20,
    this.longestToldInFull = 300,
    this.longestGiven = 4000,
    this.soundLevel = 0.02,
    this.longestSoundWithoutWords = const Duration(seconds: 3),
  });

  /// How long nobody may talk before the voice gets something to tell.
  final Duration gap;

  /// The same after the user's words, because the voice may still answer them.
  final Duration answerPause;

  /// The same before the voice goes on with something the user interrupted.
  final Duration cutOffPause;

  /// In silence, the voice starts to tell a result within 2 seconds or not at
  /// all.
  final Duration skippedAfter;

  /// Without the one that finishes something the user interrupted.
  final int maxTellings;

  /// How much of the news must be recognized in what the voice said, when it
  /// may have talked about something else.
  final double toldShare;
  final double toldShareOfSummary;

  /// The same when the user was silent. A telling in other words had 0.33, and
  /// one that confused two results had 0.07.
  final double toldShareInSilence;

  /// However long the result is, a summary has only about this many words to
  /// recognize it by.
  final int longWordsInSummary;

  /// In characters. The voice reads about 15 of them in a second.
  final int longestToldInFull;

  /// In characters. Not measured.
  final int longestGiven;

  /// From 0 to 1. Not measured on a phone.
  final double soundLevel;

  /// A louder microphone without recognized words is noise. Words arrive up to
  /// 1.5 seconds late.
  final Duration longestSoundWithoutWords;
}
