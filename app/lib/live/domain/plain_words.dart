final _betweenWords = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);

/// Only the words, to compare what was said. Punctuation and capitals differ
/// between transcripts.
String plainWords(String text) =>
    text.toLowerCase().replaceAll(_betweenWords, ' ').trim();
