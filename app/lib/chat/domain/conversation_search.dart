enum ConversationMatch { none, similar, exact }

final class ConversationSearch {
  new(String query) : _query = query.trim().toLowerCase();

  final String _query;
  late final List<_Term> _terms = _tokens
      .allMatches(_query)
      .map(_Term.new)
      .toList();
  late final bool _canMatchTypos = _terms.any((term) => term.edits > 0);

  bool get isEmpty => _query.isEmpty;

  ConversationMatch match(String title, String? preview) {
    final heading = title.toLowerCase();
    if (heading.contains(_query)) return ConversationMatch.exact;
    final message = preview?.toLowerCase();
    if (message != null && message.contains(_query)) {
      return ConversationMatch.exact;
    }
    if (!_canMatchTypos) return ConversationMatch.none;
    if (_matchesPhrase(heading) ||
        (message != null && message != heading && _matchesPhrase(message))) {
      return ConversationMatch.similar;
    }
    return ConversationMatch.none;
  }

  bool _matchesPhrase(String text) {
    final tokens = _tokens.allMatches(text);
    if (_terms.length == 1) return tokens.any(_terms.first.matches);
    final words = tokens.toList(growable: false);
    for (var start = 0; start <= words.length - _terms.length; start++) {
      var i = 0;
      while (i < _terms.length && _terms[i].matches(words[start + i])) {
        i++;
      }
      if (i == _terms.length) return true;
    }
    return false;
  }
}

final _tokens = RegExp(r'([\p{L}\p{M}]+)|\p{N}+|\S', unicode: true);

final class _Term {
  new(RegExpMatch token)
    : text = token[0]!,
      letters = token[1]?.runes.toList(growable: false) ?? const <int>[];

  final String text;
  final List<int> letters;
  late final int edits = _allowedEdits(letters.length);

  bool matches(RegExpMatch token) {
    final difference = (token.end - token.start - text.length).abs();
    if (difference == 0 && token.input.startsWith(text, token.start)) {
      return true;
    }
    if (edits == 0 || difference > 2 * edits) return false;
    final word = token[1];
    if (word == null) return false;
    final other = word.runes.toList(growable: false);
    final limit = _allowedEdits(other.length);
    return _withinEdits(letters, other, 0, 0, edits < limit ? edits : limit);
  }
}

int _allowedEdits(int length) => switch (length) {
  < 4 => 0,
  < 8 => 1,
  _ => 2,
};

bool _withinEdits(
  List<int> a,
  List<int> b,
  int startA,
  int startB,
  int remaining,
) {
  var i = startA;
  var j = startB;
  if (((a.length - i) - (b.length - j)).abs() > remaining) return false;
  while (i < a.length && j < b.length && a[i] == b[j]) {
    i++;
    j++;
  }
  if (i == a.length || j == b.length) return true;
  if (remaining == 0) return false;

  final swap =
      i + 1 < a.length &&
      j + 1 < b.length &&
      a[i] == b[j + 1] &&
      a[i + 1] == b[j];
  return (swap && _withinEdits(a, b, i + 2, j + 2, remaining - 1)) ||
      _withinEdits(a, b, i + 1, j + 1, remaining - 1) ||
      _withinEdits(a, b, i + 1, j, remaining - 1) ||
      _withinEdits(a, b, i, j + 1, remaining - 1);
}
