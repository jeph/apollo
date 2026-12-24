import 'package:apollo/live/domain/plain_words.dart';

/// What the voice says, and nothing else in the same turn, when the user wants
/// Hermes to stop everything.
const stopPhrase = 'Hermes, stop.';

final String _phrase = plainWords(stopPhrase);

bool isStopPhrase(String text) => plainWords(text) == _phrase;

/// Whether the words so far can still become the phrase.
bool mayBecomeStopPhrase(String text) => _phrase.startsWith(plainWords(text));
