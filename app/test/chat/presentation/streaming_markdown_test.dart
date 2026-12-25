import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/presentation/external_links.dart';
import 'package:apollo/chat/presentation/markdown/apollo_markdown_body.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _reply(
  String data, {
  bool streaming = true,
  bool? selectable,
  int? streamGeneration,
  List<Uri>? opened,
  Key? key,
}) => ExternalLinks(
  launch: (uri) async {
    opened?.add(uri);
    return true;
  },
  child: MaterialApp(
    theme: ApolloTheme.dark(),
    home: Scaffold(
      body: SingleChildScrollView(
        child: ApolloMarkdownBody(
          key: key,
          data: data,
          selectable: selectable ?? !streaming,
          streaming: streaming,
          streamGeneration: streamGeneration,
        ),
      ),
    ),
  ),
);

Widget _comparison(String data) => MaterialApp(
  theme: ApolloTheme.light(),
  home: Scaffold(
    body: SingleChildScrollView(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final streaming in [true, false])
            Expanded(
              child: ApolloMarkdownBody(
                data: data,
                selectable: false,
                streaming: streaming,
              ),
            ),
        ],
      ),
    ),
  ),
);

List<(String, double)> _rendered(WidgetTester tester, Finder body) => [
  for (final text in tester.widgetList<RichText>(
    find.descendant(of: body, matching: find.byType(RichText)),
  ))
    (text.text.toPlainText(), tester.getTopLeft(find.byWidget(text)).dy),
];

void main() {
  group('Streaming Markdown', () {
    testWidgets('should reuse settled text and keep its links tappable while '
        'rendering each new chunk', (tester) async {
      const prefix = '[Docs](https://example.org)\r\n\r\n';
      final opened = <Uri>[];
      await tester.pumpWidget(_reply('${prefix}a', opened: opened));
      final docs = tester.widget<Text>(find.text('Docs'));
      for (final tail in ['ab', 'abc', 'abc\n\nCafé', 'abc\n\nCafé 日本語']) {
        await tester.pumpWidget(_reply('$prefix$tail', opened: opened));
        expect(find.text(tail.split('\n').last), findsOneWidget);
        expect(tester.widget<Text>(find.text('Docs')), same(docs));
      }
      await tester.tap(find.text('Docs'));
      await tester.pump();
      expect(opened, [Uri.parse('https://example.org')]);
    });

    testWidgets('should match full-document text and layout at split fences, '
        'loose lists, tables and Unicode boundaries', (tester) async {
      final source = StringBuffer();
      for (final delta in [
        '## Results\n',
        '\nCafé e',
        '\u0301 日本語\n\n``',
        '`dart\nfinal x = 1;\n\n',
        'print(x);\n``',
        '`\n\n1',
        '. One\n\n',
        '2',
        '. Two\n\n    - Nested\n\n',
        '    More text\n\nTable\n\n| A | B |\n| -',
        '-- | --- |\n| x |',
        ' y |\n\n~~~text\nfoo\n\nbar\n~~',
        '~\n\nNext\n\n    code\n\n    more\n\nDone',
      ]) {
        source.write(delta);
        final data = source.toString();
        await tester.pumpWidget(_comparison(data));
        final replies = find.byType(ApolloMarkdownBody);
        expect(
          _rendered(tester, replies.first),
          _rendered(tester, replies.last),
          reason: data,
        );
      }
    });

    for (final (description, source) in [
      (
        'nested lists, tasks, tables and footnotes',
        '7. Seven\n8. **Eight**\n   - Café\n   - 日本語\n9. Nine\n\n'
            '- [x] Done\n- [ ] Open\n\n| A | B |\n| - | -: |\n| x | |\n\n'
            'Note[^1]\n\n[^1]: Footnote',
      ),
      (
        'a table that turns into two and then into text',
        'Menu\n\n| A | B |\n| - | -: |\n| x | |\n| **y** | z |\n| v | w |\n'
            '| - | - |\n| u | |\n> Quote\n\nEnd',
      ),
      (
        'tables with HTML or nothing above them',
        '\n|---|---|\n| 1 | 2 |\n| 3 | 4 |\n\nMenu\n\n'
            '<!-- prettier-ignore -->\n| A | B |\n| - | - |\n| x | y |\n'
            '| z | |\n| v | w |',
      ),
    ]) {
      testWidgets('should look like the finished reply after every character '
          'of $description', (tester) async {
        for (var end = 1; end <= source.length; end++) {
          await tester.pumpWidget(_comparison(source.substring(0, end)));
          final replies = find.byType(ApolloMarkdownBody);
          expect(
            _rendered(tester, replies.first),
            _rendered(tester, replies.last),
            reason: source.substring(0, end),
          );
        }
      });
    }

    testWidgets('should keep the finished items of an open list built while '
        'the next item arrives', (tester) async {
      await tester.pumpWidget(_reply('3. Three\n4. Fo'));
      final first = tester.widget<Text>(find.text('Three'));

      await tester.pumpWidget(_reply('3. Three\n4. Four\n5. Five'));

      expect(tester.widget<Text>(find.text('Three')), same(first));
      expect(find.text('5.'), findsOneWidget);
      expect(find.text('Five'), findsOneWidget);
    });

    testWidgets('should resolve late reference definitions across sections '
        'and discard them on replacement', (tester) async {
      final opened = <Uri>[];
      const start = '[Guide][ref]\n\nMore\n\n[ref]';
      await tester.pumpWidget(_reply(start, opened: opened));
      expect(find.text('[Guide][ref]'), findsOneWidget);
      await tester.pumpWidget(
        _reply('$start: https://example.org/guide', opened: opened),
      );
      await tester.tap(find.text('Guide'));
      await tester.pump();
      expect(opened, [Uri.parse('https://example.org/guide')]);
      await tester.pumpWidget(_reply('[Guide][ref]\n\nRetry', opened: opened));
      expect(find.text('[Guide][ref]'), findsOneWidget);
      expect(find.text('More'), findsNothing);
      await tester.pumpWidget(_reply('Other\n\nA longer replacement'));
      expect(find.text('[Guide][ref]'), findsNothing);
      expect(find.text('Other'), findsOneWidget);
      await tester.pumpWidget(_reply(''));
      expect(find.text('Other'), findsNothing);
    });

    testWidgets('should resolve a definition that only the finished reply '
        'contains', (tester) async {
      const streamed = 'See [Guide][ref]\n\n| A |\n| - |\n| x |\n| y |';
      Widget history(Widget reply) =>
          MarkdownHistoryScope(retained: null, child: reply);
      await tester.pumpWidget(history(_reply(streamed)));
      expect(find.text('See [Guide][ref]'), findsOneWidget);

      await tester.pumpWidget(
        history(
          _reply(
            '$streamed\n| z |\n\n[ref]: https://example.org',
            streaming: false,
          ),
        ),
      );

      expect(find.textContaining('[Guide]'), findsNothing);
      expect(find.text('See Guide', findRichText: true), findsWidgets);
      expect(find.text('z', findRichText: true), findsWidgets);
    });

    for (final (description, source) in [
      (
        'HTML directly above a table',
        'Menu\n\n<!-- prettier-ignore -->\n| A | B |\n| - | - |\n| 1 | 2 |\n'
            '| 3 | 4 |\n| 5 | 6 |',
      ),
      (
        'definitions in a list',
        'See [1] and [b].\n\nSources:\n\n- [1]: https://example.org/a\n'
            '- [ ] [b]: https://example.org/b',
      ),
      ('a definition in a quote', 'See [1].\n\n> [1]: https://example.org'),
      (
        'a definition split across lines',
        'See [the guide].\n\nMore\n\n[the\nguide]: https://example.org',
      ),
    ]) {
      testWidgets('should finish like a freshly opened reply with '
          '$description', (tester) async {
        Widget history(Widget reply, {Key? key}) =>
            MarkdownHistoryScope(key: key, retained: null, child: reply);
        final reply = _reply(source, streaming: false, selectable: false);
        for (var end = 1; end <= source.length; end++) {
          await tester.pumpWidget(history(_reply(source.substring(0, end))));
        }
        await tester.pumpWidget(history(reply));
        final body = find.byType(ApolloMarkdownBody);
        final finished = _rendered(tester, body);

        await tester.pumpWidget(history(reply, key: UniqueKey()));

        expect(finished, isNotEmpty);
        expect(finished, _rendered(tester, body));
      });
    }

    testWidgets('should keep diagram columns and formatting unchanged when '
        'more text follows the closing fence', (tester) async {
      const diagram = '┌──────┐    +---+\n│ link │───▶| B |\n└──────┘    +---+';
      const block = '```text\n$diagram\n```';
      TextSpan span() =>
          tester.widget<Text>(find.text(diagram)).textSpan! as TextSpan;
      await tester.pumpWidget(_reply('$block\nMore'));
      final settled = span();
      await tester.pumpWidget(_reply('$block\nMore detail'));
      expect(span(), same(settled));
      await tester.pumpWidget(_reply('$block\nMore detail', streaming: false));
      final completed = tester.widget<SelectableText>(
        find.ancestor(
          of: find.text(diagram),
          matching: find.byType(SelectableText),
        ),
      );
      expect(completed.textSpan, settled);
    });

    testWidgets('should highlight only after the matching fence closes even '
        'without a blank line', (tester) async {
      const start = '~~~~dart\r\nfinal n = 42;\r\n~~~\r\n';
      TextSpan code() =>
          tester.widget<Text>(find.textContaining('final n')).textSpan!
              as TextSpan;
      await tester.pumpWidget(_reply(start));
      expect(code().children, isNull);
      await tester.pumpWidget(_reply('$start~~~~\r\nNext'));
      expect(code().children, isNotEmpty);
      expect(code().toPlainText(), 'final n = 42;\n~~~');
    });

    testWidgets('should keep text above a bare fence settled and avoid an '
        'extra gap after the diagram', (tester) async {
      const opening = 'Diagram\n\n```\n';
      await tester.pumpWidget(_reply(opening));
      final title = tester.widget<Text>(find.text('Diagram'));
      await tester.pumpWidget(_reply('${opening}a -> b'));
      expect(tester.widget<Text>(find.text('Diagram')), same(title));
      const closed = '${opening}a -> b\n```\n';
      await tester.pumpWidget(_reply(closed));
      final body = find.byType(ApolloMarkdownBody);
      final size = tester.getSize(body);
      await tester.pumpWidget(_reply('$closed\n'));
      expect(tester.getSize(body), size);
    });

    testWidgets('should highlight unchanged code and restore selection on '
        'completion exactly as in a freshly opened message', (tester) async {
      const source = 'Intro\n\n```dart\nfinal n = 42;\n```\n\nDone';
      await tester.pumpWidget(_reply(source));
      expect(find.byType(EditableText), findsNothing);
      await tester.pumpWidget(_reply(source, streaming: false));
      List<String> selections() => tester
          .widgetList<EditableText>(find.byType(EditableText))
          .map((text) => text.controller.text)
          .toList();
      TextSpan? code() => tester
          .widgetList<SelectableText>(find.byType(SelectableText))
          .singleWhere(
            (text) => text.textSpan?.toPlainText() == 'final n = 42;',
          )
          .textSpan;
      final completed = selections();
      final highlighted = code();
      expect(completed, ['Intro', 'final n = 42;', 'Done']);
      expect(highlighted?.children, isNotEmpty);
      await tester.pumpWidget(
        _reply(source, streaming: false, key: const ValueKey('reopened')),
      );
      expect(selections(), completed);
      expect(code(), highlighted);
    });

    testWidgets(
      'should preserve settled sections when code contains slice or type '
      'brackets followed by a colon',
      (tester) async {
        const prefix = 'Settled intro\n\n';
        await tester.pumpWidget(
          _reply('${prefix}Checking code', streamGeneration: 1),
        );
        final intro = tester.widget<Text>(find.text('Settled intro'));

        await tester.pumpWidget(
          _reply(
            '$prefix```python\nfor item in items[1:]:\n    pass\n```',
            streamGeneration: 1,
          ),
        );
        expect(tester.widget<Text>(find.text('Settled intro')), same(intro));

        await tester.pumpWidget(
          _reply('Replacement after reset', streamGeneration: 2),
        );
        expect(find.text('Settled intro'), findsNothing);
        expect(find.text('Replacement after reset'), findsOneWidget);
      },
    );
  });
}
