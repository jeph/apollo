import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/chat_widget_helpers.dart';

String _lines(String name, int count) =>
    [for (var line = 1; line <= count; line++) '$name $line.'].join('\n\n');

ChatMessage _message(String chat, int id, String content) => ChatMessage(
  localId: id,
  conversationId: chat,
  role: id.isOdd ? ChatMessageRole.user : ChatMessageRole.assistant,
  content: content,
  createdAt: DateTime.utc(2026),
);

final List<ChatMessage> _history = [
  _message('streaming', 1, 'First question'),
  _message('streaming', 2, _lines('Earlier', 40)),
  _message('streaming', 3, 'Second question'),
];

Future<void> _show(
  WidgetTester tester,
  List<ChatMessage> messages, {
  ValueNotifier<String>? reply,
}) => tester.pumpWidget(
  MaterialApp(
    theme: ApolloTheme.dark(),
    builder: withDraftScope,
    home: ConversationScreen(
      conversation: null,
      timeline: [
        for (final message in messages) PersistedMessageEntry(message),
      ],
      streamingText: reply,
      isWorking: reply != null,
      now: DateTime.utc(2026),
      onOpenMenu: () {},
      onStartNewConversation: () {},
      onSubmitMessage: (_, {required attachments}) async => true,
    ),
  ),
);

Future<void> _showOtherChat(WidgetTester tester) async {
  await _show(tester, [_message('other', 4, 'Another chat')]);
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _scrollUp(WidgetTester tester, double distance) async {
  await tester.timedDrag(
    find.byType(CustomScrollView),
    Offset(0, distance),
    const Duration(seconds: 1),
  );
  await tester.pumpAndSettle();
}

Map<String, int> _linesOnScreen(WidgetTester tester) => {
  for (final element
      in find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(RichText),
          )
          .hitTestable()
          .evaluate())
    (element.widget as RichText).text.toPlainText(): tester
        .getTopLeft(find.byWidget(element.widget))
        .dy
        .round(),
};

void main() {
  setUp(usePhoneSize);

  group('Reopening a scrolled-up chat while its reply streams', () {
    late ValueNotifier<String> reply;

    setUp(() {
      reply = ValueNotifier(_lines('Reply', 20));
      addTearDown(reply.dispose);
    });

    for (final distance in [30.0, 200.0, 900.0]) {
      testWidgets('should show the same lines after another chat when '
          'scrolled $distance px up', (tester) async {
        await _show(tester, _history, reply: reply);
        await _scrollUp(tester, distance);
        final before = _linesOnScreen(tester);

        await _showOtherChat(tester);
        await _show(tester, _history, reply: reply);

        expect(_linesOnScreen(tester), before);
      });

      testWidgets('should show the same lines after the screen was closed when '
          'scrolled $distance px up', (tester) async {
        final storage = PageStorageBucket();
        Widget screen() => MaterialApp(
          theme: ApolloTheme.dark(),
          builder: withDraftScope,
          home: PageStorage(
            bucket: storage,
            child: ConversationScreen(
              conversation: null,
              timeline: [
                for (final message in _history) PersistedMessageEntry(message),
              ],
              streamingText: reply,
              isWorking: true,
              now: DateTime.utc(2026),
              onOpenMenu: () {},
              onStartNewConversation: () {},
              onSubmitMessage: (_, {required attachments}) async => true,
            ),
          ),
        );
        await tester.pumpWidget(screen());
        await _scrollUp(tester, distance);
        final before = _linesOnScreen(tester);

        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(screen());

        expect(_linesOnScreen(tester), before);
      });
    }

    testWidgets('should show the same lines when the reply grew meanwhile', (
      tester,
    ) async {
      await _show(tester, _history, reply: reply);
      await _scrollUp(tester, 200);
      final before = _linesOnScreen(tester);

      await _showOtherChat(tester);
      reply.value = _lines('Reply', 50);
      await _show(tester, _history, reply: reply);

      expect(_linesOnScreen(tester), before);
    });

    testWidgets('should show the same lines when the reply finished '
        'meanwhile', (tester) async {
      await _show(tester, _history, reply: reply);
      await _scrollUp(tester, 200);
      final before = _linesOnScreen(tester);

      await _showOtherChat(tester);
      await _show(tester, [
        ..._history,
        _message('streaming', 6, _lines('Reply', 50)),
      ]);

      expect(_linesOnScreen(tester).keys, before.keys);
    });

    testWidgets('should open at the newest line when only the beginning of the '
        'reply is there', (tester) async {
      await _show(tester, _history, reply: reply);
      await _scrollUp(tester, 200);

      await _showOtherChat(tester);
      reply.value = 'Reply 1. Reply 2. Reply 3. Reply 4…';
      await _show(tester, _history, reply: reply);
      reply.value = _lines('Reply', 30);
      await tester.pump();

      expect(_linesOnScreen(tester), contains('Reply 30.'));
    });
  });
}
