import 'dart:collection';

import 'package:flutter/foundation.dart';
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

typedef _HighlightCacheKey = ({
  String code,
  String language,
  Brightness brightness,
  TextStyle baseStyle,
});

enum _CatppuccinSyntaxPalette {
  mocha(
    text: Color(0xFFCDD6F4),
    comment: Color(0xFF7F849C),
    mauve: Color(0xFFCBA6F7),
    green: Color(0xFFA6E3A1),
    peach: Color(0xFFFAB387),
    yellow: Color(0xFFF9E2AF),
    blue: Color(0xFF89B4FA),
    teal: Color(0xFF94E2D5),
    lavender: Color(0xFFB4BEFE),
    red: Color(0xFFF38BA8),
    maroon: Color(0xFFEBA0AC),
    sky: Color(0xFF89DCEB),
    pink: Color(0xFFF5C2E7),
    punctuation: Color(0xFF9399B2),
  ),
  latte(
    text: Color(0xFF4C4F69),
    comment: Color(0xFF7C7F93),
    mauve: Color(0xFF8839EF),
    green: Color(0xFF40A02B),
    peach: Color(0xFFFE640B),
    yellow: Color(0xFFDF8E1D),
    blue: Color(0xFF1E66F5),
    teal: Color(0xFF179299),
    lavender: Color(0xFF7287FD),
    red: Color(0xFFD20F39),
    maroon: Color(0xFFE64553),
    sky: Color(0xFF04A5E5),
    pink: Color(0xFFEA76CB),
    punctuation: Color(0xFF6C6F85),
  );

  new({
    required this.text,
    required this.comment,
    required this.mauve,
    required this.green,
    required this.peach,
    required this.yellow,
    required this.blue,
    required this.teal,
    required this.lavender,
    required this.red,
    required this.maroon,
    required this.sky,
    required this.pink,
    required this.punctuation,
  });

  final Color text;
  final Color comment;
  final Color mauve;
  final Color green;
  final Color peach;
  final Color yellow;
  final Color blue;
  final Color teal;
  final Color lavender;
  final Color red;
  final Color maroon;
  final Color sky;
  final Color pink;
  final Color punctuation;
}

Map<String, TextStyle> buildCatppuccinCodeTheme({
  required Brightness brightness,
  required TextStyle baseStyle,
}) {
  final palette = brightness == Brightness.dark
      ? _CatppuccinSyntaxPalette.mocha
      : _CatppuccinSyntaxPalette.latte;

  TextStyle tone(Color color, {FontStyle? fontStyle, FontWeight? fontWeight}) {
    return baseStyle.copyWith(
      color: color,
      fontStyle: fontStyle,
      fontWeight: fontWeight,
    );
  }

  final commentStyle = tone(palette.comment, fontStyle: FontStyle.italic);
  final keywordStyle = tone(palette.mauve);
  final stringStyle = tone(palette.green);
  final numberStyle = tone(palette.peach);
  final typeStyle = tone(palette.yellow);
  final functionStyle = tone(palette.blue);
  final attributeStyle = tone(palette.teal);
  final variableStyle = tone(palette.red);
  final operatorStyle = tone(palette.sky);
  final metaStyle = tone(palette.pink);

  return <String, TextStyle>{
    'root': tone(palette.text),
    'comment': commentStyle,
    'quote': commentStyle,
    'doctag': metaStyle,
    'keyword': keywordStyle,
    'formula': keywordStyle,
    'selector-tag': keywordStyle,
    'template-tag': keywordStyle,
    'string': stringStyle,
    'addition': stringStyle,
    'meta-string': stringStyle,
    'meta string': stringStyle,
    'char.escape_': metaStyle,
    'regexp': tone(palette.pink),
    'number': numberStyle,
    'literal': numberStyle,
    'variable.constant_': numberStyle,
    'type': typeStyle,
    'built_in': typeStyle,
    'title.class_': typeStyle,
    'title.class_.inherited__': typeStyle,
    'class-title': typeStyle,
    'title': functionStyle,
    'title.function_': functionStyle,
    'title.function_.invoke__': functionStyle,
    'section': functionStyle,
    'link': functionStyle,
    'attr': attributeStyle,
    'attribute': attributeStyle,
    'property': tone(palette.lavender),
    'symbol': tone(palette.maroon),
    'bullet': attributeStyle,
    'selector-class': attributeStyle,
    'selector-attr': attributeStyle,
    'selector-pseudo': attributeStyle,
    'selector-id': functionStyle,
    'variable': variableStyle,
    'variable.language_': variableStyle,
    'template-variable': variableStyle,
    'subst': variableStyle,
    'deletion': variableStyle,
    'tag': tone(palette.blue),
    'name': tone(palette.mauve),
    'params': tone(palette.maroon),
    'operator': operatorStyle,
    'punctuation': tone(palette.punctuation),
    'meta': metaStyle,
    'meta.prompt_': tone(palette.peach),
    'emphasis': baseStyle.copyWith(fontStyle: FontStyle.italic),
    'strong': baseStyle.copyWith(fontWeight: FontWeight.w700),
  };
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

final class ApolloCodeHighlighter {
  new({this._cacheCapacity = defaultHighlightCacheCapacity});

  static final ApolloCodeHighlighter shared = ApolloCodeHighlighter();

  final int _cacheCapacity;
  final _engine = Highlight();
  bool _loadedAll = false;
  final LinkedHashMap<_HighlightCacheKey, TextSpan> _cache =
      LinkedHashMap<_HighlightCacheKey, TextSpan>();

  static TextStyle plainStyle(TextStyle base, Brightness brightness) =>
      base.copyWith(
        color: brightness == Brightness.dark
            ? _CatppuccinSyntaxPalette.mocha.text
            : _CatppuccinSyntaxPalette.latte.text,
      );

  TextSpan highlight({
    required String code,
    required TextStyle baseStyle,
    required Brightness brightness,
    String? language,
  }) {
    final resolvedBase = plainStyle(baseStyle, brightness);
    final normalized = normalizeLanguageName(language);
    if (code.isEmpty || normalized == null || !_load(normalized)) {
      return TextSpan(text: code, style: resolvedBase);
    }

    final cacheKey = (
      code: code,
      language: normalized,
      brightness: brightness,
      baseStyle: resolvedBase,
    );
    final cached = _cache.remove(cacheKey);
    if (cached != null) {
      _cache[cacheKey] = cached;
      return cached;
    }

    final theme = buildCatppuccinCodeTheme(
      brightness: brightness,
      baseStyle: resolvedBase,
    );
    final result = _engine.highlight(code: code, language: normalized);
    final renderer = TextSpanRenderer(resolvedBase, theme);
    result.render(renderer);
    final span = renderer.span ?? TextSpan(text: code, style: resolvedBase);
    if (_cache.length >= _cacheCapacity) {
      _cache.remove(_cache.keys.first);
    }
    _cache[cacheKey] = span;
    return span;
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
