import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/presentation/markdown/apollo_markdown_body.dart';
import 'package:apollo/chat/presentation/markdown/code_highlighter.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Colors code when the test says so, one result for each request.
class _Tokenizer {
  final requests = <({String code, Completer<List<CodeRun>> result})>[];

  late final highlighter = ApolloCodeHighlighter(tokenizeInBackground: _start);

  Future<List<CodeRun>> _start(String code, String language) {
    final result = Completer<List<CodeRun>>();
    requests.add((code: code, result: result));
    return result.future;
  }

  void finish(int request, String scope) {
    final (:code, :result) = requests[request];
    result.complete([(end: code.length, scope: scope)]);
  }
}

Widget _body(
  String data, {
  ApolloCodeHighlighter? highlighter,
  bool streaming = false,
  bool selectable = false,
}) => ApolloMarkdownBody(
  data: data,
  highlighter: highlighter,
  streaming: streaming,
  selectable: selectable,
);

Widget _page(Widget child, {ThemeData? theme}) => MaterialApp(
  theme: theme ?? ApolloTheme.dark(),
  themeAnimationDuration: Duration.zero,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

Widget _inHistory(Widget child) =>
    MarkdownHistoryScope(retained: null, child: child);

String _dart(int lines) =>
    [for (var i = 1; i <= lines; i++) 'final line$i = "café 日本語 🚀";']
        .join('\n');

String _fence(String code, [String language = 'dart']) =>
    '```$language\n$code\n```';

String _formattedTable(int rows) {
  String row(int i) {
    final note = '[link $i](https://x.org) ${'日本 ' * (i % 5)}';
    final time = i * 7919 % 1000;
    return '| **Item** $i | `ok` ~~no~~ | $time ms | $note | more |';
  }

  return [
    '| Name | Status | Time | Notes |',
    '| :-- | :-: | --: | --- |',
    for (var i = 1; i <= rows; i++)
      if (i % 9 == 0) '| only $i |' else row(i),
  ].join('\n');
}

String _wideTable(int rows) => [
  '| A | B |',
  '| --- | --- |',
  for (var i = 0; i < rows; i++) '| ${'word ' * (i % 30)} | $i |',
].join('\n');

List<Text> _codeTexts(WidgetTester tester, String pattern) =>
    tester.widgetList<Text>(find.textContaining(pattern)).toList();

Set<Color?> _codeColors(WidgetTester tester, String pattern) {
  final colors = <Color?>{};
  for (final text in _codeTexts(tester, pattern)) {
    text.textSpan!.visitChildren((span) {
      if (span is TextSpan && span.text != null) colors.add(span.style?.color);
      return true;
    });
  }
  return colors;
}

ValueGetter<String?> _clipboard(WidgetTester tester) {
  String? copied;
  final messenger = tester.binding.defaultBinaryMessenger
    ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method != 'Clipboard.setData') return null;
      copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
      return null;
    });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return () => copied;
}

const _plain = Color(0xFFCDD6F4);
const _green = Color(0xFFA6E3A1);
const _mauve = Color(0xFFCBA6F7);
const _latteGreen = Color(0xFF40A02B);

List<(String, Rect)> _layout(WidgetTester tester, Finder body) => [
  for (final element
      in find.descendant(of: body, matching: find.byType(RichText)).evaluate())
    if (element.renderObject! as RenderBox case final box)
      (
        (element.widget as RichText).text.toPlainText(),
        box.localToGlobal(Offset.zero) & box.size,
      ),
];

void main() {
  group('Long code blocks', () {
    testWidgets('should show plain text at once and add its colors over '
        'several frames without moving anything', (tester) async {
      final tokenizer = _Tokenizer();
      await tester.pumpWidget(
        _page(
          _body(
            '${_fence(_dart(100))}\n\nBelow',
            highlighter: tokenizer.highlighter,
          ),
        ),
      );
      final layout = _layout(tester, find.byType(ApolloMarkdownBody));
      expect(find.textContaining('line100'), findsOneWidget);
      expect(_codeColors(tester, 'final line'), {_plain});

      tokenizer.finish(0, 'string');
      await tester.pump();
      expect(_codeColors(tester, 'line100'), {_green});
      expect(_codeColors(tester, 'final line'), {_plain, _green});

      await tester.pumpAndSettle();
      expect(_codeColors(tester, 'final line'), {_green});
      expect(_layout(tester, find.byType(ApolloMarkdownBody)), layout);
    });

    testWidgets('should have its colors at once when it is opened again', (
      tester,
    ) async {
      final tokenizer = _Tokenizer();
      final body = _body(
        _fence(_dart(100)),
        highlighter: tokenizer.highlighter,
      );
      await tester.pumpWidget(_page(Column(children: [body, body])));
      tokenizer.finish(0, 'string');
      await tester.pumpAndSettle();
      await tester.pumpWidget(_page(const SizedBox()));

      await tester.pumpWidget(_page(body));

      expect(_codeColors(tester, 'final line'), {_green});
      expect(tokenizer.requests, hasLength(1));
    });

    testWidgets('should ignore colors for code that has changed or gone', (
      tester,
    ) async {
      final tokenizer = _Tokenizer();
      Widget page(int lines) => _page(
        _body(_fence(_dart(lines)), highlighter: tokenizer.highlighter),
      );
      await tester.pumpWidget(page(100));
      await tester.pumpWidget(page(101));

      tokenizer.finish(0, 'string');
      await tester.pumpAndSettle();
      expect(_codeColors(tester, 'final line'), {_plain});

      tokenizer.finish(1, 'keyword');
      await tester.pumpAndSettle();
      expect(_codeColors(tester, 'final line'), {_mauve});

      await tester.pumpWidget(page(102));
      await tester.pumpWidget(_page(const SizedBox()));
      tokenizer.finish(2, 'string');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    for (final (moment, frames, line) in [
      ('before', 0, 'line85 '),
      ('while', 1, 'line1 '),
    ]) {
      testWidgets('should keep code selected that was selected $moment its '
          'colors arrive', (tester) async {
        String? selected;
        final copied = _clipboard(tester);
        final tokenizer = _Tokenizer();
        await tester.pumpWidget(
          _page(
            SelectionArea(
              onSelectionChanged: (content) => selected = content?.plainText,
              child: _inHistory(
                _body(
                  'Above\n\n${_fence(_dart(100))}\n\nBelow',
                  highlighter: tokenizer.highlighter,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        if (frames > 0) tokenizer.finish(0, 'string');
        for (var i = 0; i < frames; i++) {
          await tester.pump();
        }
        expect(_codeColors(tester, 'final line'), contains(_plain));
        final code = find.textContaining(line);
        await tester.ensureVisible(code);
        final drag = await tester.startGesture(
          tester.getTopLeft(code) + const Offset(1, 30),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await drag.moveTo(tester.getTopLeft(code) + const Offset(50, 270));
        await tester.pump();
        await drag.up();
        await tester.pump();
        final before = selected;
        expect(before!.split('\n'), hasLength(13));

        if (frames == 0) tokenizer.finish(0, 'string');
        await tester.pumpAndSettle();
        expect(_codeColors(tester, 'final line'), contains(_plain));
        final area = tester.state<SelectionAreaState>(
          find.byType(SelectionArea),
        );
        area.selectableRegion.contextMenuButtonItems
            .firstWhere((item) => item.type == ContextMenuButtonType.copy)
            .onPressed!();
        await tester.pumpAndSettle();
        expect(copied(), before);
        expect(_codeColors(tester, 'final line'), {_green});
      });
    }

    testWidgets('should stay plain when coloring fails', (tester) async {
      final tokenizer = _Tokenizer();
      await tester.pumpWidget(
        _page(_body(_fence(_dart(100)), highlighter: tokenizer.highlighter)),
      );

      tokenizer.requests.single.result.completeError(StateError('No memory'));
      await tester.pumpAndSettle();

      expect(_codeColors(tester, 'final line'), {_plain});
      expect(tester.takeException(), isNull);
    });

    testWidgets('should change its colors with the theme without being read '
        'again', (tester) async {
      final tokenizer = _Tokenizer();
      final body = _body(
        _fence(_dart(100)),
        highlighter: tokenizer.highlighter,
      );
      await tester.pumpWidget(_page(body));
      tokenizer.finish(0, 'string');
      await tester.pumpAndSettle();

      await tester.pumpWidget(_page(body, theme: ApolloTheme.light()));

      expect(_codeColors(tester, 'final line'), {_latteGreen});
      expect(tokenizer.requests, hasLength(1));
    });

    testWidgets('should copy the original code with its button', (
      tester,
    ) async {
      final copied = _clipboard(tester);
      final code = '\n${_dart(30)}\n\n\tend\n';
      await tester.pumpWidget(_page(_body(_fence(code))));

      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();

      expect(copied(), code);
    });

    for (final (description, code) in [
      ('one very long line', 'final x = "${'0123456789 ' * 500}";'),
      ('blank lines at its borders', '\n\nfirst${'\n' * 40}last\n\n\n'),
      ('exactly two chunks and a blank line', '${_dart(24)}\n'),
      ('Unicode and tabs', '\t한국어 👩‍👩‍👧\n\te\u0301 → 日本語\n' * 20),
      ('Windows line breaks', _dart(40).replaceAll('\n', '\r\n')),
    ]) {
      testWidgets('should be as large as one text with $description', (
        tester,
      ) async {
        final markdown = _fence(code, 'unknown-language');
        await tester.pumpWidget(_page(_body(markdown, selectable: true)));
        final size = tester.getSize(find.byType(ApolloMarkdownBody));
        final text = tester
            .widget<SelectableText>(find.byType(SelectableText))
            .textSpan!
            .toPlainText();

        await tester.pumpWidget(_page(_inHistory(_body(markdown))));

        final chunks = [
          for (final (text, _) in _layout(
            tester,
            find.descendant(
              of: find.byType(ApolloMarkdownBody),
              matching: find.byType(SingleChildScrollView),
            ),
          ))
            text,
        ];
        expect(tester.getSize(find.byType(ApolloMarkdownBody)), size);
        expect(chunks.join('\n'), text);
        expect(text, code.replaceAll('\r\n', '\n'));
      });
    }

    testWidgets('should show an empty block', (tester) async {
      await tester.pumpWidget(_page(_inHistory(_body('```dart\n```\n\nEnd'))));

      expect(find.text('dart'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('End')).dy,
        greaterThan(tester.getBottomLeft(find.text('dart')).dy),
      );
    });

    testWidgets('should keep the finished lines built while more of it is '
        'streamed', (tester) async {
      final start = '```dart\n${_dart(60)}\nfin';
      await tester.pumpWidget(_page(_body(start, streaming: true)));
      final before = _codeTexts(tester, 'final line');
      expect(before.length, greaterThan(2));

      await tester.pumpWidget(_page(_body('${start}al x;', streaming: true)));

      final after = _codeTexts(tester, 'final line');
      expect(find.textContaining('final x;'), findsOneWidget);
      expect(after.length, before.length);
      for (var i = 0; i < before.length - 1; i++) {
        expect(after[i], same(before[i]));
      }
    });
  });

  group('Tables', () {
    testWidgets('should rebuild only the changed cell while a table is '
        'streamed', (tester) async {
      const start =
          '| Name | Note |\n| --- | --- |\n| **Café** | [Menu](https://x.org) |'
          '\n| | `ok` |\n| Lunch | 日本';
      await tester.pumpWidget(_page(_body(start, streaming: true)));
      List<Text> cells() => tester
          .widgetList<Text>(
            find.descendant(
              of: find.byType(Table),
              matching: find.byType(Text),
            ),
          )
          .toList();
      final before = cells();

      await tester.pumpWidget(_page(_body('$start語', streaming: true)));
      final after = cells();
      expect(after, hasLength(before.length));
      for (var i = 0; i < before.length - 1; i++) {
        expect(after[i], same(before[i]));
      }
      expect(after.last.textSpan!.toPlainText(), '日本語');

      await tester.pumpWidget(
        _page(_body('$start語 |\n| Tea', streaming: true)),
      );
      expect(cells().take(after.length), after);
      expect(find.text('Tea'), findsOneWidget);
    });

    for (final (description, markdown) in [
      ('formatting, alignment and uneven rows', _formattedTable(80)),
      (
        'one column',
        [
          '| Only |',
          '| --- |',
          for (var i = 0; i < 40; i++) '| r$i |',
        ].join('\n'),
      ),
      ('text that is wider than the screen', _wideTable(40)),
    ]) {
      testWidgets('should look the same with many rows in a chat as anywhere '
          'else with $description', (tester) async {
        await tester.pumpWidget(_page(_body(markdown)));
        final body = find.byType(ApolloMarkdownBody);
        final expected = _layout(tester, body);
        final size = tester.getSize(body);
        final page = find.byType(MaterialApp);
        final image = await captureImage(tester.element(page));
        addTearDown(image.dispose);

        await tester.pumpWidget(_page(_inHistory(_body(markdown))));

        await expectLater(page, matchesReferenceImage(image));
        expect(find.byType(Table), findsNothing);
        expect(tester.getSize(body), size);
        expect(_layout(tester, body), expected);
      });
    }

    testWidgets('should be one table for screen readers with many rows in a '
        'chat', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(_page(_inHistory(_body(_formattedTable(30)))));

      final table = find.semantics.byPredicate(
        (node) => node.role == SemanticsRole.table,
      );
      final rows = <SemanticsNode>[];
      table.evaluate().single.visitChildren((row) {
        rows.add(row);
        return true;
      });

      expect(rows, hasLength(31));
      for (final row in rows) {
        expect(row.role, SemanticsRole.row);
        expect(row.childrenCount, 4);
      }
      semantics.dispose();
    });

    testWidgets('should break a cell that is wider than it looks into lines '
        'inside its column', (tester) async {
      final markdown = [
        '| A | B |',
        '| --- | --- |',
        for (var i = 0; i < 90; i++) '| ${'w' * 10} | next $i |',
        '| ${'il' * 10} | last |',
      ].join('\n');
      await tester.pumpWidget(_page(_inHistory(_body(markdown))));

      final wrapped = tester.getRect(find.text('il' * 10));
      final usual = tester.getRect(find.text('w' * 10).first);
      final next = tester.getRect(find.text('last'));
      expect(wrapped.height, 2 * usual.height);
      expect(wrapped.right, lessThanOrEqualTo(usual.right));
      expect(next.left, tester.getRect(find.text('next 1')).left);
    });
  });
}
