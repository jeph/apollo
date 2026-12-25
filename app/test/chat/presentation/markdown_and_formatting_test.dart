import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/chat/presentation/markdown/apollo_markdown_body.dart';
import 'package:apollo/chat/presentation/markdown/catppuccin_code_theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Set<Color> _collectSpanColors(InlineSpan span) {
  final colors = <Color>{};
  span.visitChildren((child) {
    final color = child.style?.color;
    if (color != null) {
      colors.add(color);
    }
    return true;
  });
  return colors;
}

void main() {
  group('Chat formatting helpers', () {
    test('should format greetings across morning, afternoon, and evening', () {
      expect(
        formatTimeOfDayGreeting(DateTime(2026, 12, 10, 8)),
        'Good morning',
      );
      expect(
        formatTimeOfDayGreeting(DateTime(2026, 12, 10, 14)),
        'Good afternoon',
      );
      expect(
        formatTimeOfDayGreeting(DateTime(2026, 12, 10, 19)),
        'Good evening',
      );
    });

    test('should format long calendar dates and relative timestamps', () {
      final today = DateTime(2026, 12, 10, 19, 26);
      final earlierDay = DateTime(2026, 12, 8, 9, 5);

      expect(formatLongCalendarDate(today), 'Thursday Dec 10');
      expect(formatConversationTimestamp(today, now: today), equals('7:26 PM'));
      expect(
        formatConversationTimestamp(earlierDay, now: today),
        equals('8 Dec'),
      );
    });

    test(
      'should resolve conversation title with preview and default fallback',
      () {
        final baseTime = DateTime.utc(2026, 12, 10, 19);
        final titled = Conversation(
          id: 'conv-1',
          title: 'Dinner on Saturday',
          latestMessagePreview: 'Find a table',
          createdAt: baseTime,
          updatedAt: baseTime,
        );
        final previewOnly = Conversation(
          id: 'conv-2',
          latestMessagePreview: 'Find a table',
          createdAt: baseTime,
          updatedAt: baseTime,
        );
        final untitled = Conversation(
          id: 'conv-3',
          createdAt: baseTime,
          updatedAt: baseTime,
        );

        expect(resolveConversationDisplayTitle(titled), 'Dinner on Saturday');
        expect(resolveConversationDisplayTitle(previewOnly), 'Find a table');
        expect(resolveConversationDisplayTitle(untitled), 'New conversation');
        expect(resolveConversationDisplayTitle(null), 'New conversation');
      },
    );

    test('should group conversations into Today, Yesterday, and Earlier '
        'and format list timestamps by recency', () {
      final now = DateTime(2026, 12, 10, 19, 26); // Thursday
      final todayConv = Conversation(
        id: 'conv-today',
        title: 'Dinner',
        createdAt: DateTime(2026, 12, 10, 16, 2),
        updatedAt: DateTime(2026, 12, 10, 16, 2),
      );
      final yesterdayConv = Conversation(
        id: 'conv-yesterday',
        title: 'Sprinkler',
        createdAt: DateTime(2026, 12, 9, 10),
        updatedAt: DateTime(2026, 12, 9, 10),
      );
      final weekConv = Conversation(
        id: 'conv-week',
        title: 'Lease',
        createdAt: DateTime(2026, 12, 7, 9),
        updatedAt: DateTime(2026, 12, 7, 9),
      );
      final olderConv = Conversation(
        id: 'conv-older',
        title: 'Tax prep',
        createdAt: DateTime(2026, 11, 20, 9),
        updatedAt: DateTime(2026, 11, 20, 9),
      );
      final lastYearConv = Conversation(
        id: 'conv-last-year',
        title: 'Archive',
        createdAt: DateTime(2025, 10, 5, 9),
        updatedAt: DateTime(2025, 10, 5, 9),
      );

      final sections = groupConversationsByDate([
        todayConv,
        yesterdayConv,
        weekConv,
        olderConv,
        lastYearConv,
      ], now: now);

      expect(
        sections.map((s) => s.label),
        equals(['Today', 'Yesterday', 'Earlier']),
      );
      expect(
        sections[0].conversations.map((c) => c.id),
        equals(['conv-today']),
      );
      expect(
        sections[1].conversations.map((c) => c.id),
        equals(['conv-yesterday']),
      );
      expect(
        sections[2].conversations.map((c) => c.id),
        equals(['conv-week', 'conv-older', 'conv-last-year']),
      );

      expect(
        formatConversationListTimestamp(todayConv.updatedAt, now: now),
        equals('4:02 PM'),
      );
      expect(
        formatConversationListTimestamp(yesterdayConv.updatedAt, now: now),
        equals('Wed'),
      );
      expect(
        formatConversationListTimestamp(weekConv.updatedAt, now: now),
        equals('Mon'),
      );
      expect(
        formatConversationListTimestamp(olderConv.updatedAt, now: now),
        equals('20 Nov'),
      );
      expect(
        formatConversationListTimestamp(lastYearConv.updatedAt, now: now),
        equals('5 Oct 2025'),
      );
    });
  });

  group('ApolloCodeHighlighter', () {
    test('should apply Catppuccin Mocha and Latte syntax colors for known '
        'languages and fall back cleanly for unknown or empty code', () {
      const sampleDart = '''
// Greeting helper
final String greeting = "Hello 🚀";
int answer(int x) => x + 42;
''';
      const baseStyle = TextStyle(
        fontFamily: apolloMonoFontFamily,
        fontSize: 13,
      );

      final mochaSpan = ApolloCodeHighlighter.shared.highlight(
        code: sampleDart,
        baseStyle: baseStyle,
        brightness: Brightness.dark,
        language: 'dart',
      );
      final mochaColors = _collectSpanColors(mochaSpan);
      expect(mochaColors.length, greaterThanOrEqualTo(4));
      expect(mochaColors, contains(const Color(0xFFCBA6F7)));
      expect(mochaColors, contains(const Color(0xFFA6E3A1)));

      final latteSpan = ApolloCodeHighlighter.shared.highlight(
        code: sampleDart,
        baseStyle: baseStyle,
        brightness: Brightness.light,
        language: 'dart',
      );
      final latteColors = _collectSpanColors(latteSpan);
      expect(latteColors.length, greaterThanOrEqualTo(4));
      expect(latteColors, contains(const Color(0xFF8839EF)));
      expect(latteColors, contains(const Color(0xFF40A02B)));

      final [aliasSpan, bashSpan] = [
        for (final language in ['shellsession', 'bash'])
          ApolloCodeHighlighter.shared.highlight(
            code: 'if true; then echo "hi"; fi',
            baseStyle: baseStyle,
            brightness: Brightness.dark,
            language: language,
          ),
      ];
      expect(aliasSpan, bashSpan);

      final fallbackSpan = ApolloCodeHighlighter.shared.highlight(
        code: 'plain text',
        baseStyle: baseStyle,
        brightness: Brightness.dark,
        language: 'unknown-lang-xyz',
      );
      expect(fallbackSpan.toPlainText(), equals('plain text'));

      final emptySpan = ApolloCodeHighlighter.shared.highlight(
        code: '',
        baseStyle: baseStyle,
        brightness: Brightness.dark,
        language: 'python',
      );
      expect(emptySpan.toPlainText(), isEmpty);

      final cachedHighlighter = ApolloCodeHighlighter(cacheCapacity: 2);
      final firstHit = cachedHighlighter.highlight(
        code: sampleDart,
        baseStyle: baseStyle,
        brightness: Brightness.dark,
        language: 'dart',
      );
      final secondHit = cachedHighlighter.highlight(
        code: sampleDart,
        baseStyle: baseStyle,
        brightness: Brightness.dark,
        language: 'dart',
      );
      expect(identical(firstHit, secondHit), isTrue);
    });

    for (final (language, code) in [
      ('html', '<style>a { color: red; }</style>'),
      ('toml', '[server]\nport = 80'),
      ('golang', 'func main() { return nil }'),
      ('haskell', 'main = putStrLn "hi"'),
    ]) {
      test('should color $language code in a new highlighter', () {
        final span = ApolloCodeHighlighter().highlight(
          code: code,
          baseStyle: const TextStyle(fontSize: 13),
          brightness: Brightness.dark,
          language: language,
        );
        expect(span.toPlainText(), code);
        expect(_collectSpanColors(span).length, greaterThanOrEqualTo(3));
      });
    }
  });

  group('ApolloMarkdownBody', () {
    void captureClipboard(WidgetTester tester, ValueChanged<String> onCopy) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<Object?, Object?>;
            onCopy(args['text']! as String);
          }
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      });
    }

    testWidgets('should copy a long-pressed word from a formatted list', (
      tester,
    ) async {
      String? copied;
      captureClipboard(tester, (text) => copied = text);
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.dark(),
          home: const Scaffold(
            body: Center(child: ApolloMarkdownBody(data: '- **Spend** points')),
          ),
        ),
      );

      final item = find.text('Spend points', findRichText: true).first;
      await tester.longPressAt(tester.getTopLeft(item) + const Offset(8, 10));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();

      expect(copied, 'Spend');
      expect(find.text('Copy'), findsNothing);
    });

    testWidgets(
      'should render rich Markdown, syntax-highlighted code blocks with copy, '
      'and wide tables without overflow on a narrow phone',
      (tester) async {
        String? copiedClipboardText;
        captureClipboard(tester, (text) => copiedClipboardText = text);

        const markdown = '''
# Heading One

Here is **bold**, *italic*, `inline_code()`, and a [Hermes link](https://example.com/hermes).

> Quoted note with Unicode: café & 日本語 🚀

- First bullet
- Second bullet

```python
def greet(name: str) -> str:
    return f"Hello, {name}! This is a deliberately very long single code line to verify horizontal scrolling without overflow."
```

| Restaurant | Neighborhood | Reservation Time | Walk Distance | Seating Notes |
| --- | --- | --- | --- | --- |
| Osteria Lume | North Quarter | 7:15 PM | 12 min walk | Counter seats near kitchen |
| Via Tessa | Old Town | 7:30 PM | 8 min walk | Quiet back room table |
''';

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            theme: ApolloTheme.dark(),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(20),
                child: ApolloMarkdownBody(data: markdown),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Heading One'), findsOneWidget);
        expect(find.text('python'), findsOneWidget);
        expect(find.text('Copy'), findsOneWidget);
        expect(find.text('Via Tessa'), findsOneWidget);

        await tester.tap(find.text('Copy'));
        await tester.pump();

        expect(find.text('Copied'), findsOneWidget);
        expect(copiedClipboardText, contains('def greet(name: str) -> str:'));

        await tester.pump(const Duration(seconds: 3));
        expect(find.text('Copy'), findsOneWidget);
      },
    );

    testWidgets(
      'should render incomplete streaming Markdown cleanly in non-selectable '
      'mode without errors',
      (tester) async {
        const partialMarkdown = '''
Checking **in progress

```python
def stream_step(i):
    return f"chunk-{i} 🚀"
''';

        await tester.pumpWidget(
          MaterialApp(
            theme: ApolloTheme.dark(),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(20),
                child: ApolloMarkdownBody(
                  data: partialMarkdown,
                  selectable: false,
                  streaming: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('python'), findsOneWidget);
        expect(find.textContaining('stream_step'), findsOneWidget);
      },
    );
  });
}
