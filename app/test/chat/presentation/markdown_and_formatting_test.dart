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

      expect(formatLongCalendarDate(today), 'Thursday 10 December');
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

      expect(ApolloCodeHighlighter.shared.supportsLanguage('py'), isTrue);
      expect(
        ApolloCodeHighlighter.shared.supportsLanguage('unknown-lang-xyz'),
        isFalse,
      );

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
  });

  group('ApolloMarkdownBody', () {
    testWidgets(
      'should render rich Markdown, syntax-highlighted code blocks with copy, '
      'and wide tables without overflow on a narrow phone',
      (tester) async {
        String? copiedClipboardText;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              final args = call.arguments as Map<Object?, Object?>;
              copiedClipboardText = args['text'] as String?;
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

        String? tappedHref;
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
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: ApolloMarkdownBody(
                  data: markdown,
                  onTapLink: (_, href) => tappedHref = href,
                ),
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
        expect(tappedHref, isNull);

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
