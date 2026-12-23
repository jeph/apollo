import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/presentation/assistant_all_chats.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';

void main() {
  late TestChatStack stack;
  late List<Object> opened;

  final list = find.byType(AssistantAllChats);

  setUp(usePhoneSize);
  setUp(() async {
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    stack = await TestChatStack.open();
    opened = [];
  });
  tearDown(() => stack.dispose());

  Future<void> connect(
    WidgetTester tester,
    int chats, {
    List<InboxCard> inbox = const [],
  }) async {
    stack.gatewayClient
      ..syncedInbox = inbox
      ..syncedConversations = [
        for (var i = 0; i < chats; i++)
          ChatConversationSummary(
            conversationId: '$i',
            title: 'Chat $i',
            titleSource: ChatConversationTitleSource.user,
            latestMessageId: 1,
            createdAt: stack.clock.now(),
            updatedAt: stack.clock.now().subtract(Duration(minutes: i)),
          ),
      ];
    await tester.runAsync(
      () => stack.service.connect(
        ChatGatewayTarget(
          relayUri: Uri.parse('wss://relay.test'),
          mailboxId: 'mailbox',
          deviceId: 'phone',
          deviceSecret: Uint8List(32),
          pluginPublicKey: Uint8List(32),
        ),
      ),
    );
    await settleLiveStreams(tester);
  }

  Future<void> show(
    WidgetTester tester, {
    AssistantPlace place = AssistantPlace.allChats,
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ApolloTheme.dark(),
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: child!,
        ),
        home: Material(
          child: Column(
            children: [
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 500),
                  child: AssistantAllChats(
                    chat: stack.controller,
                    place: place,
                    onOpenChat: (id, {messageId}) => opened.add(id),
                    onOpenCard: (card) => opened.add(card.cardId),
                    onOpenInbox: () => opened.add('inbox'),
                    onNewChat: () => opened.add('new'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await settleLiveStreams(tester);
  }

  InboxCard card(int id) => InboxCard(
    cardId: id,
    title: 'Message $id',
    conversationId: null,
    content: 'Backup finished',
    createdAt: stack.clock.now(),
    isRead: false,
  );

  group('AssistantAllChats', () {
    testWidgets('should list the Inbox above the chats and open either', (
      tester,
    ) async {
      await connect(tester, 2, inbox: [card(1)]);
      await show(tester);

      expect(
        tester.getTopLeft(find.text('Inbox')).dy,
        lessThan(tester.getTopLeft(find.text('Chat 0')).dy),
      );
      await tester.tap(find.text('Inbox'));
      await tester.tap(find.text('Chat 1'));
      expect(opened, ['inbox', '1']);
    });

    testWidgets('should be as tall as its chats, up to the space it has', (
      tester,
    ) async {
      await connect(tester, 1);
      await show(tester);
      expect(tester.getSize(list).height, lessThan(300));

      await connect(tester, 50);
      await settleLiveStreams(tester);
      expect(tester.getSize(list).height, 500);
      await tester.fling(find.text('Chat 1'), const Offset(0, -900), 2000);
      await tester.pumpAndSettle();
      expect(find.text('Chat 1'), findsNothing);
    });

    testWidgets('should offer a new chat when there is none, also with large '
        'text', (tester) async {
      await connect(tester, 0);
      await show(tester, textScale: 2);

      await tester.ensureVisible(find.text('New conversation'));
      await tester.pump();
      await tester.tap(find.text('New conversation'));
      expect(opened, ['new']);
    });

    testWidgets('should follow the answers of working chats live', (
      tester,
    ) async {
      stack.controller.visibility
        ..primary(null, foreground: true)
        ..assistant(null, open: true);
      await connect(tester, 2);
      await show(tester);

      stack.gatewayClient.emitEvent(
        ChatTurnEvent(
          conversationId: '1',
          status: ChatTurnStatus.started,
          timestamp: stack.clock.now(),
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);

      expect(stack.gatewayClient.previews, {'1'});
    });

    testWidgets('should find a chat by its title', (tester) async {
      await connect(tester, 30);
      await show(tester);

      await tester.enterText(find.byType(TextField), 'Chat 27');
      await settleLiveStreams(tester, settleAnimations: false);
      await tester.tap(find.bySemanticsLabel(RegExp('^Chat 27')));
      expect(opened, ['27']);
    });

    testWidgets('should show the Inbox, mark it read and open a message', (
      tester,
    ) async {
      await connect(tester, 0, inbox: [card(1), card(2)]);
      await show(tester, place: AssistantPlace.inbox);
      expect(tester.getSize(list).height, lessThan(500));

      await tester.tap(find.text('Reply').last);
      expect(opened, hasLength(1));
      expect(stack.controller.inboxCards.every((card) => card.isRead), isTrue);
    });
  });
}
