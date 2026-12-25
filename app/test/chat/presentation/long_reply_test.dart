import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/chat_widget_helpers.dart';

const _frame = Duration(milliseconds: 16);

String _paragraph(int message, int number) =>
    'Message $message paragraph $number — café 日本語 🚀';

String _longReply(int message, {int paragraphs = 60}) =>
    [for (var i = 1; i <= paragraphs; i++) _paragraph(message, i)].join('\n\n');

ChatMessage _message(
  int id, {
  String? content,
  String conversationId = 'long',
}) => ChatMessage(
  localId: id,
  conversationId: conversationId,
  role: id.isOdd ? ChatMessageRole.user : ChatMessageRole.assistant,
  content: content ?? (id.isOdd ? 'Question $id' : _longReply(id)),
  createdAt: DateTime.utc(2026),
);

Widget _chat({
  required List<ChatMessage> messages,
  ValueNotifier<String>? streamingText,
  double width = 390,
}) => MaterialApp(
  theme: ApolloTheme.dark(),
  builder: withDraftScope,
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      child: ConversationScreen(
        conversation: null,
        timeline: [
          for (final message in messages) PersistedMessageEntry(message),
        ],
        streamingText: streamingText,
        isWorking: streamingText != null,
        now: DateTime.utc(2026),
        onOpenMenu: () {},
        onStartNewConversation: () {},
        onSubmitMessage: (_, {required attachments}) async => true,
      ),
    ),
  ),
);

String _codeLines(String name, int count) =>
    [for (var i = 1; i <= count; i++) '$name(line_$i, "café 日本語")'].join('\n');

String _table(String name, int rows) => [
  '| $name | Note |',
  '| --- | ---: |',
  for (var i = 1; i <= rows; i++) '| $name row $i | **bold** `$i` 日本 |',
].join('\n');

String _nested(String prefix, String markdown) =>
    [for (final line in markdown.split('\n')) '$prefix$line'].join('\n');

String _codeAndTables(String name) {
  final itemCode = _nested('  ', '```js\n${_codeLines('$name.item', 50)}\n```');
  final quotedTable = _nested('> ', _table('$name.quoted', 30));
  return [
    '$name start',
    '```python\n${_codeLines('$name.first', 90)}\n```',
    '$name between',
    _table(name, 45),
    '- $name item\n\n$itemCode\n\n  $name below the code',
    '> $name quote\n>\n$quotedTable',
    '$name end',
  ].join('\n\n');
}

ScrollPosition _position(WidgetTester tester) => tester
    .widget<CustomScrollView>(find.byType(CustomScrollView))
    .controller!
    .position;

Map<String, double> _visibleParagraphs(WidgetTester tester) =>
    _visibleTexts(tester, containing: 'paragraph');

Map<String, double> _visibleTexts(WidgetTester tester, {String? containing}) {
  final view = tester.getRect(find.byType(CustomScrollView));
  return {
    for (final element
        in find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: containing == null
                  ? find.byWidgetPredicate(
                      (widget) => widget is Text && widget.textSpan != null,
                    )
                  : find.textContaining(containing),
            )
            .hitTestable()
            .evaluate())
      if (tester.getRect(find.byWidget(element.widget)) case final rect
          when rect.top >= view.top && rect.bottom <= view.bottom)
        (element.widget as Text).textSpan!.toPlainText(): rect.top,
  };
}

Matcher _containsAll(Map<String, double> positions) => allOf([
  for (final MapEntry(:key, :value) in positions.entries)
    containsPair(key, moreOrLessEquals(value)),
]);

Future<String?> _copyWithSelectAll(WidgetTester tester, Finder text) async {
  String? copied;
  final messenger = tester.binding.defaultBinaryMessenger
    ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
      }
      return null;
    });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  await tester.longPressAt(tester.getTopLeft(text) + const Offset(8, 10));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Select all'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Copy').last);
  await tester.pumpAndSettle();
  return copied;
}

void main() {
  group('Long replies', () {
    setUp(usePhoneSize);

    testWidgets('should open at the end of a reply and add its beginning over '
        'the next frames without moving the text on screen', (tester) async {
      await tester.pumpWidget(_chat(messages: [_message(1), _message(2)]));
      final beginning = find.text(_paragraph(2, 1), skipOffstage: false);
      final opened = _visibleParagraphs(tester);

      expect(opened, contains(_paragraph(2, 60)));
      expect(beginning, findsNothing);

      await tester.pumpAndSettle();

      expect(beginning, findsOneWidget);
      expect(_visibleParagraphs(tester), opened);
    });

    testWidgets('should move text by exactly the scrolled distance while '
        'replies above and below are still being added', (tester) async {
      await tester.pumpWidget(
        _chat(messages: [for (var id = 1; id <= 12; id++) _message(id)]),
      );
      final position = _position(tester);
      for (final distance in [
        for (var i = 0; i < 60; i++) 170.0,
        for (var i = 0; i < 40; i++) -230.0,
        for (var i = 0; i < 20; i++) 290.0,
      ]) {
        final before = _visibleParagraphs(tester);
        position.jumpTo(position.pixels + distance);
        await tester.pump(_frame);
        final after = _visibleParagraphs(tester);

        final shared = before.keys.where(after.containsKey);
        expect(shared, isNotEmpty);
        for (final text in shared) {
          expect(after[text]! - before[text]!, moreOrLessEquals(distance));
        }
      }
    });

    testWidgets('should keep a reply built after it scrolls out of view', (
      tester,
    ) async {
      await tester.pumpWidget(
        _chat(messages: [for (var id = 1; id <= 6; id++) _message(id)]),
      );
      await tester.pumpAndSettle();
      final end = find.text(_paragraph(6, 60));
      final built = tester.element(end);
      final position = _position(tester)..jumpTo(4000);
      await tester.pumpAndSettle();
      expect(end.hitTestable(), findsNothing);

      position.jumpTo(0);
      await tester.pump();

      expect(tester.element(end), same(built));
    });

    testWidgets('should copy a whole reply with Select all', (tester) async {
      await tester.pumpWidget(_chat(messages: [_message(2)]));
      await tester.pumpAndSettle();

      final copied = await _copyWithSelectAll(
        tester,
        find.text(_paragraph(2, 60)),
      );

      expect(copied, _longReply(2).replaceAll('\n\n', '\n'));
    });

    testWidgets('should keep the end of a streamed reply in place when it '
        'finishes', (tester) async {
      final stream = ValueNotifier(_longReply(2));
      addTearDown(stream.dispose);
      await tester.pumpWidget(
        _chat(messages: [_message(1)], streamingText: stream),
      );
      await tester.pump();
      final streamed = _visibleParagraphs(tester);

      await tester.pumpWidget(_chat(messages: [_message(1), _message(2)]));
      expect(_visibleParagraphs(tester), streamed);

      await tester.pump(_frame);
      expect(_visibleParagraphs(tester), streamed);
    });

    testWidgets('should keep the reader in place when a message arrives while '
        'the reply is still being added', (tester) async {
      final messages = [for (var id = 1; id <= 7; id++) _message(id)];
      await tester.pumpWidget(_chat(messages: messages));
      _position(tester).jumpTo(600);
      await tester.pump(_frame);
      final before = _visibleParagraphs(tester);
      expect(before, isNotEmpty);

      await tester.pumpWidget(
        _chat(
          messages: [
            ...messages,
            _message(8, content: 'Done'),
          ],
        ),
      );
      expect(_visibleParagraphs(tester), before);

      await tester.pumpAndSettle();
      expect(_visibleParagraphs(tester), before);
    });

    testWidgets('should fill the screen and stay near the same line when the '
        'window widens while the reply is still being added', (tester) async {
      tester.view.physicalSize = const Size(900, 844);
      final messages = [for (var id = 1; id <= 4; id++) _message(id)];
      await tester.pumpWidget(_chat(messages: messages));
      _position(tester).jumpTo(500);
      await tester.pump(_frame);
      final before = _visibleParagraphs(tester).keys;

      await tester.pumpWidget(_chat(messages: messages, width: 700));

      final after = _visibleParagraphs(tester);
      final viewTop = tester.getTopLeft(find.byType(CustomScrollView)).dy;
      expect(after.values.reduce(math.min), lessThan(viewTop + 50));
      expect(after.keys, anyElement(isIn(before)));
    });

    for (final (name, content, beginning) in [
      (
        'a code block',
        'Above\n\n```python\n${_codeLines('f', 200)}\n```\n\nBelow',
        'Above',
      ),
      (
        'a code block in a list item',
        '- Above\n\n${_nested('  ', '```js\n${_codeLines('f', 200)}\n```')}'
            '\n\n  Below',
        'Above',
      ),
      (
        'two code blocks in a quote',
        '> Above\n>\n${_nested('> ', '```js\n${_codeLines('f', 90)}\n```')}\n'
            '>\n${_nested('> ', '```js\n${_codeLines('g', 90)}\n```')}\n>\n'
            '> Below',
        'Above',
      ),
      ('a table', 'Above\n\n${_table('A', 100)}\n\nBelow', 'Above'),
      (
        'a table in a list item',
        '- Above\n\n${_nested('  ', _table('A', 100))}',
        'Above',
      ),
      ('nothing but code', '```python\n${_codeLines('f', 200)}\n```', 'python'),
    ]) {
      testWidgets('should open at the end of $name and add its beginning over '
          'the next frames without moving the text on screen', (tester) async {
        await tester.pumpWidget(
          _chat(messages: [_message(2, content: content)]),
        );
        final position = _position(tester);
        final opened = _visibleTexts(tester);
        final heights = [position.maxScrollExtent];
        while (tester.binding.hasScheduledFrame && heights.length < 100) {
          await tester.pump(_frame);
          expect(_visibleTexts(tester), opened);
          heights.add(position.maxScrollExtent);
        }

        final growth = [
          for (var i = 1; i < heights.length; i++) heights[i] - heights[i - 1],
        ];
        expect(growth.reduce(math.max), lessThan(500));
        expect(growth.where((height) => height > 0).length, greaterThan(5));
        position.jumpTo(position.maxScrollExtent);
        await tester.pump();
        expect(find.text(beginning).hitTestable(), findsOneWidget);
      });
    }

    testWidgets('should move text by exactly the scrolled distance through '
        'code and tables that are still being added', (tester) async {
      await tester.pumpWidget(
        _chat(
          messages: [
            for (final (index, name) in ['a', 'b', 'c'].indexed)
              _message(2 * index + 2, content: _codeAndTables(name)),
          ],
        ),
      );
      final position = _position(tester);
      for (final distance in [
        for (var i = 0; i < 70; i++) 170.0,
        for (var i = 0; i < 40; i++) -190.0,
        for (var i = 0; i < 40; i++) 205.0,
      ]) {
        final before = _visibleTexts(tester);
        final pixels = position.pixels;
        position.jumpTo(math.min(pixels + distance, position.maxScrollExtent));
        final moved = position.pixels - pixels;
        await tester.pump(_frame);
        final after = _visibleTexts(tester);

        final shared = before.keys.where(after.containsKey);
        expect(shared, isNotEmpty);
        for (final text in shared) {
          expect(after[text]! - before[text]!, moreOrLessEquals(moved));
        }
      }
    });

    testWidgets('should keep a finished code block built after it scrolls out '
        'of view', (tester) async {
      await tester.pumpWidget(
        _chat(
          messages: [
            for (var id = 1; id <= 5; id++) _message(id),
            _message(6, content: '```\n${_codeLines('f', 200)}\n```'),
          ],
        ),
      );
      await tester.pumpAndSettle();
      final end = find.textContaining('f(line_200,');
      final built = tester.element(end);
      final position = _position(tester)..jumpTo(9000);
      await tester.pumpAndSettle();
      expect(end.hitTestable(), findsNothing);

      position.jumpTo(0);
      await tester.pump();

      expect(tester.element(end), same(built));
    });

    testWidgets('should copy code with its blank lines and tables with '
        'Select all', (tester) async {
      final code = [
        '',
        for (var i = 2; i <= 40; i++)
          if (i % 12 < 2) '' else '\tline $i  日本語 🚀',
        '',
      ].join('\n');
      final content =
          'Start\n\n```text\n$code\n```\n\n${_table('A', 20)}\n\nEnd';
      await tester.pumpWidget(_chat(messages: [_message(2, content: content)]));
      await tester.pumpAndSettle();

      final copied = await _copyWithSelectAll(tester, find.text('End'));

      final cells = [
        'ANote',
        for (var i = 1; i <= 20; i++) 'A row ${i}bold $i 日本',
      ].join();
      expect(copied, 'Start\n$code\n$cells\nEnd');
    });

    testWidgets('should keep the end of streamed code and tables in place when '
        'the reply finishes and more of its text arrives', (tester) async {
      final reply = _codeAndTables('a');
      final stream = ValueNotifier(reply.substring(0, reply.length - 3));
      addTearDown(stream.dispose);
      await tester.pumpWidget(
        _chat(messages: [_message(1)], streamingText: stream),
      );
      await tester.pumpAndSettle();
      final streamed = _visibleTexts(tester)..remove('a');
      expect(streamed, isNotEmpty);

      await tester.pumpWidget(
        _chat(
          messages: [
            _message(1),
            _message(2, content: reply),
          ],
        ),
      );
      expect(find.text('a end'), findsOneWidget);
      expect(_visibleTexts(tester), _containsAll(streamed));

      await tester.pumpAndSettle();
      expect(_visibleTexts(tester), _containsAll(streamed));
    });

    testWidgets('should fill the screen and stay near the same line when the '
        'window widens while code and tables are still being added', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 844);
      final messages = [_message(2, content: _codeAndTables('a'))];
      await tester.pumpWidget(_chat(messages: messages));
      _position(tester).jumpTo(900);
      await tester.pump(_frame);
      final before = _visibleTexts(tester).keys;

      await tester.pumpWidget(_chat(messages: messages, width: 700));
      final viewTop = tester.getTopLeft(find.byType(CustomScrollView)).dy;
      final widened = _visibleTexts(tester);
      expect(widened.values.reduce(math.min), lessThan(viewTop + 300));
      expect(widened.keys, anyElement(isIn(before)));

      await tester.pumpAndSettle();
      expect(_visibleTexts(tester), _containsAll(widened));
    });

    for (final (name, content) in [
      ('code', '```python\n${_codeLines('f', 400)}\n```'),
      ('a table', _table('A', 150)),
    ]) {
      testWidgets('should keep $name in place when the width changes while it '
          'is still being added', (tester) async {
        // The phone-sized view would clamp the wider chat back to 390.
        tester.view.physicalSize = const Size(900, 844);
        final messages = [_message(2, content: content)];
        await tester.pumpWidget(_chat(messages: messages));
        _position(tester).jumpTo(300);
        await tester.pump(_frame);
        final before = _visibleTexts(tester);
        expect(before, isNotEmpty);

        await tester.pumpWidget(_chat(messages: messages, width: 391));

        expect(_visibleTexts(tester), _containsAll(before));
      });
    }

    for (final (name, content) in [
      ('a code block', '```python\n${_codeLines('f', 600)}\n```'),
      ('a table', _table('A', 150)),
      ('paragraphs', _longReply(2, paragraphs: 200)),
    ]) {
      testWidgets('should reopen at the same lines after the chat was left '
          'while $name was still being added', (tester) async {
        final messages = [_message(1), _message(2, content: content)];
        await tester.pumpWidget(_chat(messages: messages));
        _position(tester).jumpTo(150);
        await tester.pump(_frame);
        await tester.pump(_frame);
        final before = _visibleTexts(tester);
        expect(before, isNotEmpty);
        expect(tester.binding.hasScheduledFrame, isTrue);

        await tester.pumpWidget(
          _chat(messages: [_message(3, conversationId: 'other')]),
        );
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpWidget(_chat(messages: messages));

        expect(_visibleTexts(tester), _containsAll(before));
      });
    }

    for (final offset in [150.0, 9000.0]) {
      testWidgets('should keep the same lines on screen when a long message '
          'arrives while reading $offset px up', (tester) async {
        final messages = [for (var id = 1; id <= 8; id++) _message(id)];
        await tester.pumpWidget(_chat(messages: messages));
        await tester.pumpAndSettle();
        while (_position(tester).pixels < offset) {
          final position = _position(tester);
          position.jumpTo(math.min(offset, position.pixels + 400));
          await tester.pump(_frame);
        }
        await tester.pumpAndSettle();
        final before = _visibleParagraphs(tester);

        await tester.pumpWidget(
          _chat(
            messages: [
              ...messages,
              _message(9, content: _longReply(9)),
            ],
          ),
        );
        await tester.pumpAndSettle();

        final after = _visibleParagraphs(tester);
        expect(after.keys, before.keys);
        for (final paragraph in before.keys) {
          expect(after[paragraph], moreOrLessEquals(before[paragraph]!));
        }
      });
    }
  });
}
