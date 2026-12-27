import 'package:apollo/live/domain/plain_words.dart';

/// What the voice, which has no tools, says when the user wants Hermes to stop
/// everything. It should say nothing else in the same turn.
const stopPhrase = 'Hermes, stop.';

bool isStopSignal(String text) => plainWords(text) == plainWords(stopPhrase);

/// Whether the words so far can still become the signal.
bool mayBecomeStopSignal(String text) =>
    plainWords(stopPhrase).startsWith(plainWords(text));
