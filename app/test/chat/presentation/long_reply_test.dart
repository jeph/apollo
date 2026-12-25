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

ChatMessage _message(int id, {String? content}) => ChatMessage(
  localId: id,
  conversationId: 'long',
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

ScrollPosition _position(WidgetTester tester) => tester
    .widget<CustomScrollView>(find.byType(CustomScrollView))
    .controller!
    .position;

Map<String, double> _visibleParagraphs(WidgetTester tester) {
  final view = tester.getRect(find.byType(CustomScrollView));
  return {
    for (final element
        in find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.textContaining('paragraph'),
            )
            .hitTestable()
            .evaluate())
      if (tester.getRect(find.byWidget(element.widget)) case final rect
          when rect.top >= view.top && rect.bottom <= view.bottom)
        (element.widget as Text).textSpan!.toPlainText(): rect.top,
  };
}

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
  await tester.tap(find.text('Copy'));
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
