/// Something in one of Android's shaders that has no counterpart in Flutter's.
class const AgslException(
  final String path,
  final int line,
  final String problem,
) implements Exception {
  @override
  String toString() => '$path:$line: $problem';
}

class const AgslToken(
  final String text, {
  required final int start,
  required final int line,
  required final bool isWord,
}) {
  int get end => start + text.length;
}

/// It has a [count] if it is an array. Its `uniform` and its `;` are the
/// [first] and the [last] of its tokens in the file.
class const UniformDeclaration({
  required final AgslToken type,
  required final AgslToken name,
  required final int? count,
  required final int first,
  required final int last,
});

/// One of Android's shader files. Comments aren't among its [tokens].
class AgslSource(final String path, final String text) {
  late final List<AgslToken> tokens = _readTokens();
  late final List<UniformDeclaration> uniforms = [
    for (final (i, token) in tokens.indexed)
      if (token.text == 'uniform') _readUniform(i),
  ];

  static final _pattern = RegExp(
    r'//[^\n]*|/\*.*?\*/|\s+'
    r'|(?<word>[A-Za-z_]\w*)'
    r'|(?<rest>(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?'
    r'|[-+*/<>=!]=|&&|\|\||\+\+|--|[-+*/%<>=!?:;,.(){}\[\]])',
    dotAll: true,
  );

  Never fail(AgslToken token, String problem) =>
      throw AgslException(path, token.line, problem);

  List<AgslToken> _readTokens() {
    final found = <AgslToken>[];
    var line = 1;
    var at = 0;
    while (at < text.length) {
      final match = _pattern.matchAsPrefix(text, at) as RegExpMatch?;
      if (match == null) {
        throw AgslException(path, line, "'${text[at]}' isn't supported");
      }
      final word = match.namedGroup('word');
      if (word ?? match.namedGroup('rest') case final token?) {
        found.add(
          AgslToken(token, start: at, line: line, isWord: word != null),
        );
      }
      line += '\n'.allMatches(match[0]!).length;
      at = match.end;
    }
    return found;
  }

  UniformDeclaration _readUniform(int first) {
    final statement = tokens
        .skip(first)
        .takeWhile((token) => token.text != ';')
        .toList();
    final last = first + statement.length;
    if (last == tokens.length) fail(tokens[first], "a ';' is missing");
    final count = switch (statement.skip(3).map((t) => t.text).toList()) {
      [] => null,
      ['[', final number, ']'] => int.tryParse(number) ?? 0,
      _ => 0,
    };
    if (statement.length < 3 || count == 0) {
      fail(
        tokens[first],
        "only 'uniform type name;' and 'uniform type name[number];' "
        'are supported',
      );
    }
    return UniformDeclaration(
      type: statement[1],
      name: statement[2],
      count: count,
      first: first,
      last: last,
    );
  }
}
