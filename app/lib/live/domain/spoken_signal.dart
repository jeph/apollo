import 'package:apollo/live/domain/plain_words.dart';

/// What the voice, which has no tools, wants from the app. It says the phrase
/// and should say nothing else in the same turn, always as an answer to the
/// user.
enum SpokenSignal {
  /// The user wants Hermes to stop everything.
  stopHermes('Hermes, stop.', ['Hermes stop', 'Hermes to stop']),

  /// The user asks about something that only the shared screen could show.
  seeScreen('Can you show me?', ['can you show me', 'can show']),

  /// The user no longer wants to share the screen.
  leaveScreen("I'll stop looking.", [
    'stop looking',
    'stops looking',
    'stopped looking',
  ]);

  new(this.phrase, this._echoes);

  final String phrase;

  /// How a note about the screen puts it when someone wrote the phrase there.
  /// The voice then reads out the phrase itself.
  final List<String> _echoes;

  bool _isOnScreen(String? note) =>
      note != null && _echoes.any((echo) => containsWords(note, echo));

  /// In calls in other languages, the voice sometimes adds a sentence to
  /// "Can you show me?" Asking for the screen does no harm, so that counts too.
  bool _isIn(String text) =>
      _is(text) ||
      (this == seeScreen && _is(_firstSentence.stringMatch(text) ?? ''));

  bool _is(String text) => plainWords(text) == plainWords(phrase);
}

/// What is on the screen that the user shares or is asked to share. `note` is
/// what the voice knows of it.
typedef ScreenInCall = ({String? note});

final _firstSentence = RegExp('^[^.!?…]*[.!?…]');

/// The voice may also read a phrase out from the screen. That is no signal, and
/// neither is the end of sharing when nothing is shared.
Iterable<SpokenSignal> possibleSignals(ScreenInCall? screen) =>
    SpokenSignal.values.where(
      (signal) =>
          (screen != null || signal != SpokenSignal.leaveScreen) &&
          !signal._isOnScreen(screen?.note),
    );

extension SpokenSignals on Iterable<SpokenSignal> {
  SpokenSignal? signalIn(String text) =>
      where((signal) => signal._isIn(text)).firstOrNull;

  /// Whether the words so far can still become a signal.
  bool mayBecomeSignal(String text) {
    final words = plainWords(text);
    return any(
      (signal) =>
          signal._isIn(text) || plainWords(signal.phrase).startsWith(words),
    );
  }
}
