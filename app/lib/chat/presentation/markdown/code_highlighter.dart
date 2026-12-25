import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:apollo/chat/presentation/markdown/catppuccin_code_theme.dart';
import 'package:flutter/painting.dart';
import 'package:re_highlight/languages/all.dart';
import 'package:re_highlight/languages/bash.dart';
import 'package:re_highlight/languages/c.dart';
import 'package:re_highlight/languages/cpp.dart';
import 'package:re_highlight/languages/csharp.dart';
import 'package:re_highlight/languages/css.dart';
import 'package:re_highlight/languages/dart.dart';
import 'package:re_highlight/languages/diff.dart';
import 'package:re_highlight/languages/dockerfile.dart';
import 'package:re_highlight/languages/go.dart';
import 'package:re_highlight/languages/graphql.dart';
import 'package:re_highlight/languages/ini.dart';
import 'package:re_highlight/languages/java.dart';
import 'package:re_highlight/languages/javascript.dart';
import 'package:re_highlight/languages/json.dart';
import 'package:re_highlight/languages/kotlin.dart';
import 'package:re_highlight/languages/markdown.dart';
import 'package:re_highlight/languages/objectivec.dart';
import 'package:re_highlight/languages/php.dart';
import 'package:re_highlight/languages/plaintext.dart';
import 'package:re_highlight/languages/powershell.dart';
import 'package:re_highlight/languages/python.dart';
import 'package:re_highlight/languages/ruby.dart';
import 'package:re_highlight/languages/rust.dart';
import 'package:re_highlight/languages/shell.dart';
import 'package:re_highlight/languages/sql.dart';
import 'package:re_highlight/languages/swift.dart';
import 'package:re_highlight/languages/typescript.dart';
import 'package:re_highlight/languages/xml.dart';
import 'package:re_highlight/languages/yaml.dart';
import 'package:re_highlight/re_highlight.dart';

const defaultHighlightCacheCapacity = 64;

/// A stretch of code in one syntax scope. It starts where the one before ends.
typedef CodeRun = ({int end, String? scope});

typedef CodeTokenizer = Future<List<CodeRun>> Function(
  String code,
  String language,
);

typedef _HighlightCacheKey = ({String code, String language});

/// Code with its syntax, but without colors.
final class HighlightedCode {
  const new(this.code, this._runs);

  const new plain(String code) : this(code, const []);

  final String code;
  final List<CodeRun> _runs;

  bool get isPlain => _runs.every((run) => run.scope == null);

  /// Colors one part of the code.
  TextSpan span(Map<String, TextStyle> theme, {int start = 0, int? end}) {
    final last = end ?? code.length;
    final plain = theme[plainCodeScope];
    if (isPlain) {
      return TextSpan(text: code.substring(start, last), style: plain);
    }
    final children = <TextSpan>[];
    var from = start;
    for (var i = _runAt(start); from < last; i++) {
      final (end: runEnd, :scope) = _runs[i];
      final to = math.min(runEnd, last);
      children.add(
        TextSpan(text: code.substring(from, to), style: theme[scope] ?? plain),
      );
      from = to;
    }
    return TextSpan(style: plain, children: children);
  }

  int _runAt(int offset) {
    var low = 0;
    var high = _runs.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (_runs[middle].end > offset) {
        high = middle;
      } else {
        low = middle + 1;
      }
    }
    return low;
  }
}

final class ApolloCodeHighlighter {
  new({
    this._cacheCapacity = defaultHighlightCacheCapacity,
    this._tokenizeInBackground = _tokenizeInIsolate,
  });

  static final ApolloCodeHighlighter shared = ApolloCodeHighlighter();

  /// About a millisecond of work. Anything longer goes to the background.
  static const _immediateLength = 1000;

  final int _cacheCapacity;
  final CodeTokenizer _tokenizeInBackground;
  final _syntax = _Syntax();
  final _cache = <_HighlightCacheKey, HighlightedCode>{};
  final _running = <_HighlightCacheKey, Future<HighlightedCode>>{};

  /// Returns short and already known code at once.
  FutureOr<HighlightedCode> highlight(String code, String? language) {
    final normalized = normalizeLanguageName(language);
    if (code.isEmpty || normalized == null || normalized == 'plaintext') {
      return HighlightedCode.plain(code);
    }
    final key = (code: code, language: normalized);
    if (_cache.remove(key) case final cached?) return _cache[key] = cached;
    if (code.length <= _immediateLength) {
      return _remember(key, _syntax.tokenize(code, normalized));
    }
    return _running[key] ??= _highlightInBackground(key);
  }

  Future<HighlightedCode> _highlightInBackground(_HighlightCacheKey key) async {
    try {
      return _remember(
        key,
        await _tokenizeInBackground(key.code, key.language),
      );
    } on Object {
      return HighlightedCode.plain(key.code);
    } finally {
      unawaited(_running.remove(key));
    }
  }

  HighlightedCode _remember(_HighlightCacheKey key, List<CodeRun> runs) {
    if (_cache.length >= _cacheCapacity) _cache.remove(_cache.keys.first);
    return _cache[key] = HighlightedCode(key.code, runs);
  }

  static String? normalizeLanguageName(String? raw) {
    if (raw == null) {
      return null;
    }
    final trimmed = raw.trim().toLowerCase();
    if (trimmed.isEmpty) {
      return null;
    }
    return switch (trimmed) {
      'sh' || 'zsh' || 'shellsession' => 'bash',
      'py' => 'python',
      'js' || 'jsx' => 'javascript',
      'ts' || 'tsx' => 'typescript',
      'rs' => 'rust',
      'kt' => 'kotlin',
      'yml' => 'yaml',
      'md' => 'markdown',
      'objc' => 'objectivec',
      'cs' => 'csharp',
      'rb' => 'ruby',
      'html' => 'xml',
      'c#' => 'csharp',
      'c++' => 'cpp',
      'console' => 'shell',
      'docker' => 'dockerfile',
      'golang' => 'go',
      'patch' => 'diff',
      'text' || 'txt' => 'plaintext',
      'toml' => 'ini',
      _ => trimmed,
    };
  }
}

Future<List<CodeRun>> _tokenizeInIsolate(String code, String language) =>
    Isolate.run(() => _Syntax().tokenize(code, language));

final class _Syntax {
  final _engine = Highlight();
  bool _loadedAll = false;

  List<CodeRun> tokenize(String code, String language) {
    if (!_load(language)) return const [];
    final collector = _RunCollector(code);
    _engine.highlight(code: code, language: language).render(collector);
    return collector.runs;
  }

  /// Registering all 190 languages takes most of a frame, so that only happens
  /// for a language that isn't common.
  bool _load(String language) {
    if (_engine.getLanguage(language) != null) return true;
    if (_commonLanguages[language] case (final mode, final embedded)?) {
      _engine.registerLanguage(language, mode());
      embedded.forEach(_load);
      return true;
    }
    if (_loadedAll) return false;
    _loadedAll = true;
    _engine.registerLanguages(builtinAllLanguages);
    return _engine.getLanguage(language) != null;
  }
}

final class _RunCollector implements HighlightRenderer {
  new(this._code);

  final String _code;
  final _scopes = <String?>[];
  final _runs = <CodeRun>[];
  int _end = 0;
  bool _matchesCode = true;

  /// Empty if the highlighter left out or changed some of the code.
  List<CodeRun> get runs =>
      _matchesCode && _end == _code.length ? _runs : const [];

  @override
  void addText(String text) {
    _matchesCode = _matchesCode && _code.startsWith(text, _end);
    if (!_matchesCode) return;
    _end += text.length;
    final scope = _scopes.lastOrNull;
    if (_runs.lastOrNull?.scope == scope && _runs.isNotEmpty) {
      _runs.removeLast();
    }
    _runs.add((end: _end, scope: scope));
  }

  @override
  void openNode(DataNode node) => _scopes.add(node.scope);

  @override
  void closeNode(DataNode node) => _scopes.removeLast();
}

/// Each common language, with the languages that can appear inside it.
final _commonLanguages = <String, (Mode Function(), List<String>)>{
  'bash': (() => langBash, const []),
  'c': (() => langC, const []),
  'cpp': (() => langCpp, const []),
  'csharp': (() => langCsharp, const []),
  'css': (() => langCss, const []),
  'dart': (() => langDart, const ['markdown']),
  'diff': (() => langDiff, const []),
  'dockerfile': (() => langDockerfile, const ['bash']),
  'go': (() => langGo, const []),
  'graphql': (() => langGraphql, const []),
  'ini': (() => langIni, const []),
  'java': (() => langJava, const []),
  'javascript': (() => langJavascript, const ['css', 'graphql', 'xml']),
  'json': (() => langJson, const []),
  'kotlin': (() => langKotlin, const []),
  'markdown': (() => langMarkdown, const ['xml']),
  'objectivec': (() => langObjectivec, const []),
  'php': (() => langPhp, const []),
  'plaintext': (() => langPlaintext, const []),
  'powershell': (() => langPowershell, const []),
  'python': (() => langPython, const []),
  'ruby': (() => langRuby, const []),
  'rust': (() => langRust, const []),
  'shell': (() => langShell, const ['bash']),
  'sql': (() => langSql, const []),
  'swift': (() => langSwift, const []),
  'typescript': (() => langTypescript, const ['css', 'graphql', 'xml']),
  'xml': (() => langXml, const ['css', 'javascript']),
  'yaml': (() => langYaml, const ['ruby']),
};
