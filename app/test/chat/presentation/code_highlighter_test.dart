import 'dart:async';

import 'package:apollo/chat/presentation/markdown/catppuccin_code_theme.dart';
import 'package:apollo/chat/presentation/markdown/code_highlighter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _mauve = Color(0xFFCBA6F7);
const _plain = Color(0xFFCDD6F4);
const _red = Color(0xFFF38BA8);
const _peach = Color(0xFFFAB387);
const _green = Color(0xFFA6E3A1);
const _yellow = Color(0xFFF9E2AF);
const _blue = Color(0xFF89B4FA);
const _latteMauve = Color(0xFF8839EF);
const _latteGreen = Color(0xFF40A02B);

Map<String, TextStyle> _theme([Brightness brightness = Brightness.dark]) =>
    buildCatppuccinCodeTheme(
      brightness: brightness,
      baseStyle: const TextStyle(fontSize: 13),
    );

Set<Color> _colors(InlineSpan span) {
  final colors = <Color>{};
  span.visitChildren((child) {
    if (child.style?.color case final color?) colors.add(color);
    return true;
  });
  return colors;
}

String _longDart(int statements) =>
    [for (var i = 0; i < statements; i++) 'final x$i = "café 🚀";'].join('\n');

void main() {
  group('ApolloCodeHighlighter', () {
    test('should color short code at once for dark and light', () {
      const code = '// Greeting 🚀\nfinal String greeting = "Hello";\n';

      final highlighted =
          ApolloCodeHighlighter().highlight(code, 'dart') as HighlightedCode;

      final dark = highlighted.span(_theme());
      expect(dark.toPlainText(), code);
      expect(_colors(dark), containsAll([_mauve, _green]));
      expect(
        _colors(highlighted.span(_theme(Brightness.light))),
        containsAll([_latteMauve, _latteGreen]),
      );
    });

    for (final (language, code) in [
      ('html', '<style>a { color: red; }</style>'),
      ('toml', '[server]\nport = 80'),
      ('golang', 'func main() { return nil }'),
      ('haskell', 'main = putStrLn "hi"'),
      ('shellsession', 'if true; then echo "hi"; fi'),
    ]) {
      test('should color $language code in a new highlighter', () {
        final span = (ApolloCodeHighlighter().highlight(
          code,
          language,
        ) as HighlightedCode).span(_theme());
        expect(span.toPlainText(), code);
        expect(_colors(span).length, greaterThanOrEqualTo(3));
      });
    }

    for (final (description, code, language) in [
      ('empty code', '', 'python'),
      ('an unknown language', 'plain text', 'unknown-lang-xyz'),
      ('no language', 'plain text', null),
      ('long plain text', 'a -> b\n' * 400, 'text'),
    ]) {
      test('should leave $description plain without a background run', () {
        final highlighter = ApolloCodeHighlighter(
          tokenizeInBackground: (_, _) => fail('Unexpected background run'),
        );
        final highlighted =
            highlighter.highlight(code, language) as HighlightedCode;
        expect(highlighted.isPlain, isTrue);
        expect(highlighted.span(_theme()).toPlainText(), code);
      });
    }

    test('should give a part of the code the same colors as the whole', () {
      const code = 'final a = "日本語";\n/* two\nlines */ final b = 42;';
      final highlighted =
          ApolloCodeHighlighter().highlight(code, 'dart') as HighlightedCode;
      List<(String, Color?)> characters(TextSpan span) => [
        for (final child in span.children!.cast<TextSpan>())
          for (final character in child.text!.split(''))
            (character, child.style?.color),
      ];
      final whole = characters(highlighted.span(_theme()));

      for (var start = 0; start < code.length; start += 5) {
        for (var end = start + 1; end <= code.length; end += 7) {
          expect(
            characters(highlighted.span(_theme(), start: start, end: end)),
            whole.sublist(start, end),
          );
        }
      }
    });

    test('should color each part of nested code by its innermost scope', () {
      const code = r'final a = "x ${b + 42} y";';
      final span = (ApolloCodeHighlighter().highlight(
        code,
        'dart',
      ) as HighlightedCode).span(_theme());

      expect(
        [
          for (final child in span.children!.cast<TextSpan>())
            if (child.text!.trim().isNotEmpty)
              (child.text, (child.style ?? span.style)?.color),
        ],
        [
          ('final', _mauve),
          (' a = ', _plain),
          ('"x ', _green),
          (r'${b + ', _red),
          ('42', _peach),
          ('}', _red),
          (' y"', _green),
          (';', _plain),
        ],
      );
    });

    test('should color the names of Python classes and functions', () {
      const code = 'class Greeter:\n    def greet(self): pass';
      final span = (ApolloCodeHighlighter().highlight(
        code,
        'python',
      ) as HighlightedCode).span(_theme());

      final colors = {
        for (final child in span.children!.cast<TextSpan>())
          child.text: child.style?.color,
      };
      expect((colors['Greeter'], colors['greet']), (_yellow, _blue));
    });

    test('should color long code in the background and know it from then '
        'on', () async {
      final highlighter = ApolloCodeHighlighter();
      final code = _longDart(200);

      final pending = highlighter.highlight(code, 'dart');
      expect(pending, isA<Future<HighlightedCode>>());
      final highlighted = await pending;

      expect(highlighted.span(_theme()).toPlainText(), code);
      expect(
        _colors(highlighted.span(_theme())),
        containsAll([_mauve, _green]),
      );
      expect(highlighter.highlight(code, 'dart'), same(highlighted));
    });

    test('should run only once for code that is requested again while it is '
        'being colored', () async {
      final runs = <Completer<List<CodeRun>>>[];
      final highlighter = ApolloCodeHighlighter(
        tokenizeInBackground: (_, _) {
          runs.add(Completer());
          return runs.last.future;
        },
      );
      final code = _longDart(200);

      final requests = [
        highlighter.highlight(code, 'dart'),
        highlighter.highlight(_longDart(200), 'dart'),
      ];
      runs.single.complete([(end: code.length, scope: 'string')]);

      final results = await Future.wait(requests.map(Future.value));
      expect(results.last, same(results.first));
    });

    test('should return plain code after a failure and try again next '
        'time', () async {
      var runs = 0;
      final highlighter = ApolloCodeHighlighter(
        tokenizeInBackground: (code, _) async {
          if (runs++ == 0) throw StateError('No memory');
          return [(end: code.length, scope: 'string')];
        },
      );
      final code = _longDart(200);

      final failed = await highlighter.highlight(code, 'dart');
      final retried = await highlighter.highlight(code, 'dart');

      expect(failed.span(_theme()).toPlainText(), code);
      expect(failed.isPlain, isTrue);
      expect(_colors(retried.span(_theme())), contains(_green));
    });

    test('should forget the code that was used longest ago', () async {
      final requested = <String>[];
      final highlighter = ApolloCodeHighlighter(
        cacheCapacity: 2,
        tokenizeInBackground: (code, _) async {
          requested.add(code);
          return [(end: code.length, scope: 'string')];
        },
      );
      final [first, second, third] = [
        for (final length in [200, 201, 202]) _longDart(length),
      ];

      for (final code in [first, second, first, third, first, second]) {
        await highlighter.highlight(code, 'dart');
      }

      expect(requested, [first, second, third, second]);
    });
  });
}
