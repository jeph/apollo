/// Chosen after real calls on 2026-12-24, unless noted otherwise.
abstract final class DeliveryRules() {
  /// How long nobody may talk before the voice gets something to tell.
  static const gap = Duration(milliseconds: 700);

  /// The same after the user's words, because the voice may still answer them.
  static const answerPause = Duration(seconds: 3);

  /// The same before the voice is asked again, after the user interrupted it or
  /// it talked about something else.
  static const retryPause = Duration(seconds: 3);

  /// In silence, the voice starts to tell a result within 2 seconds or not at
  /// all.
  static const skippedAfter = Duration(seconds: 6);

  /// More of that time for a new long result, because the voice takes in all of
  /// it before it says a word. In real calls, it needed 5.5 seconds for 2,900
  /// characters.
  static const readingTimePerCharacter = Duration(milliseconds: 2);
  static const longestReadingTime = Duration(seconds: 16);

  /// How much of the news must be recognized in what the voice said, so that it
  /// told the news whatever else it said.
  static const toldShare = 0.6;
  static const toldShareOfSummary = 0.25;

  /// Enough when the user was silent and no other news fits better. A telling
  /// in other words had 0.33, and one that confused two results had 0.07.
  static const toldShareInSilence = 0.15;

  /// However long the result is, a summary has only about this many words to
  /// recognize it by.
  static const longWordsInSummary = 20;

  /// With fewer words that aren't in the request too, news can't be told apart
  /// from "I'm still looking".
  static const fewestOwnWords = 2;

  /// In characters. The voice reads about 15 of them in a second.
  static const longestToldInFull = 300;

  /// In characters. Every talk shares some words with a very long result, so
  /// only its beginning and end count. Not measured.
  static const longestExcerpt = 4000;

  /// The model needs 1.6 seconds in the median and rarely more than 2.
  static const longestJudgement = Duration(seconds: 3);

  /// For each result.
  static const mostJudgements = 5;

  /// From 0 to 1. Not measured on a real device.
  static const soundLevel = 0.02;

  /// Sound without recognized words is noise after this. Words arrive up to
  /// 1.5 seconds late.
  static const longestSoundWithoutWords = Duration(seconds: 3);
}
