import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/presentation/markdown/apollo_markdown_body.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _reply(
  String data, {
  bool streaming = true,
  int? streamGeneration,
  ApolloMarkdownLinkHandler? onTapLink,
  Key? key,
}) => MaterialApp(
  theme: ApolloTheme.dark(),
  home: Scaffold(
    body: SingleChildScrollView(
      child: ApolloMarkdownBody(
        key: key,
        data: data,
        selectable: !streaming,
        streaming: streaming,
        streamGeneration: streamGeneration,
        onTapLink: onTapLink,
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
      final opened = <String?>[];
      void open(String _, String? href) => opened.add(href);
      await tester.pumpWidget(_reply('${prefix}a', onTapLink: open));
      final docs = tester.widget<Text>(find.text('Docs'));
      for (final tail in ['ab', 'abc', 'abc\n\nCafé', 'abc\n\nCafé 日本語']) {
        await tester.pumpWidget(_reply('$prefix$tail', onTapLink: open));
        expect(find.text(tail.split('\n').last), findsOneWidget);
        expect(tester.widget<Text>(find.text('Docs')), same(docs));
      }
      await tester.tap(find.text('Docs'));
      await tester.pump();
      expect(opened, ['https://example.org']);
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

    testWidgets('should resolve late reference definitions across sections '
        'and discard them on replacement', (tester) async {
      final opened = <String?>[];
      void open(String _, String? href) => opened.add(href);
      const start = '[Guide][ref]\n\nMore\n\n[ref]';
      await tester.pumpWidget(_reply(start, onTapLink: open));
      expect(find.text('[Guide][ref]'), findsOneWidget);
      await tester.pumpWidget(
        _reply('$start: https://example.org/guide', onTapLink: open),
      );
      await tester.tap(find.text('Guide'));
      await tester.pump();
      expect(opened, ['https://example.org/guide']);
      await tester.pumpWidget(_reply('[Guide][ref]\n\nRetry', onTapLink: open));
      expect(find.text('[Guide][ref]'), findsOneWidget);
      expect(find.text('More'), findsNothing);
      await tester.pumpWidget(_reply('Other\n\nA longer replacement'));
      expect(find.text('[Guide][ref]'), findsNothing);
      expect(find.text('Other'), findsOneWidget);
      await tester.pumpWidget(_reply(''));
      expect(find.text('Other'), findsNothing);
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
