import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/assistant/presentation/assistant_chat_row.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/assistant_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';

void main() {
  late TestChatStack stack;
  late ChatShelf shelf;
  late List<String> opened;
  late AssistantPlace place;

  final remove = find.byKey(const ValueKey('assistant-row-remove'));
  Finder circle(String id) => find.byKey(ValueKey('assistant-row-$id'));

  setUp(usePhoneSize);
  setUp(() async {
    stack = await TestChatStack.open();
    shelf = await ChatShelf.load(MemoryRemovedChatsRepository());
    opened = [];
    place = AssistantPlace.chat;
  });
  tearDown(() => stack.dispose());

  ChatConversationSummary summary(String id, {String? title, int age = 0}) =>
      ChatConversationSummary(
        conversationId: id,
        title: title ?? 'Chat $id',
        titleSource: ChatConversationTitleSource.user,
        emoji: '🍝',
        latestMessageId: 1,
        lastReadMessageId: 1,
        createdAt: stack.clock.now(),
        updatedAt: stack.clock.now().subtract(Duration(minutes: age)),
      );

  Future<void> connect(
    WidgetTester tester,
    List<ChatConversationSummary> chats, {
    List<InboxCard> inbox = const [],
  }) async {
    stack.gatewayClient
      ..syncedConversations = chats
      ..syncedInbox = inbox;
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

  Future<void> connectMany(WidgetTester tester, int count) =>
      connect(tester, [for (var i = 0; i < count; i++) summary('$i', age: i)]);

  Future<void> show(
    WidgetTester tester, {
    bool animations = true,
    double keyboard = 0,
  }) async {
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    await tester.pumpWidget(
      MaterialApp(
        theme: ApolloTheme.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: !animations),
          child: child!,
        ),
        home: StatefulBuilder(
          builder: (context, setState) => Align(
            alignment: const Alignment(0, 0.4),
            child: AssistantChatRow(
              chat: stack.controller,
              shelf: shelf,
              bubble: const ColoredBox(color: Colors.purple),
              bubbleLanded: true,
              place: place,
              onNewChat: () {
                opened.add('new');
                stack.controller.startNewConversation();
              },
              onOpenChat: (id) {
                opened.add(id);
                stack.controller.openConversation(id);
                setState(() => place = AssistantPlace.chat);
              },
              onOpenAll: () {
                opened.add('all');
                setState(() => place = AssistantPlace.allChats);
              },
            ),
          ),
        ),
      ),
    );
    await settleLiveStreams(tester);
  }

  List<String> visible(WidgetTester tester) {
    final chats = find.bySemanticsLabel(RegExp('^Chat '));
    final byLeft = {
      for (var i = 0; i < chats.evaluate().length; i++)
        tester.getTopLeft(chats.at(i)).dx: tester
            .getSemantics(chats.at(i))
            .label
            .substring('Chat '.length),
    };
    return [for (final left in byLeft.keys.toList()..sort()) byLeft[left]!];
  }

  Future<TestGesture> hold(WidgetTester tester, String id) async {
    final gesture = await tester.startGesture(tester.getCenter(circle(id)));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 200));
    return gesture;
  }

  group('AssistantChatRow', () {
    for (final (width, count, expected) in [
      (390.0, 0, 0),
      (390.0, 1, 1),
      (390.0, 50, 4),
      (320.0, 50, 3),
      (840.0, 50, 11),
    ]) {
      testWidgets('should show $expected of $count chats at $width dp', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 844);
        await connectMany(tester, count);
        await show(tester);

        expect(visible(tester), [for (var i = 0; i < expected; i++) '$i']);
        expect(find.bySemanticsLabel('New chat'), findsOneWidget);
        expect(
          tester.getTopRight(find.bySemanticsLabel(RegExp('^All chats'))).dx,
          width - 4,
        );
      });
    }

    testWidgets('should open a new chat, a chat and all chats', (tester) async {
      await connectMany(tester, 3);
      await show(tester);

      SemanticsNode node(Pattern label) =>
          tester.getSemantics(find.bySemanticsLabel(label));
      expect(node('New chat'), isSemantics(isSelected: true));

      await tester.tap(circle('1'));
      await settleLiveStreams(tester);
      expect(node('Chat 1'), isSemantics(isSelected: true));
      expect(node('New chat'), isSemantics(isSelected: false));

      await tester.tap(find.bySemanticsLabel(RegExp('^All chats')));
      await settleLiveStreams(tester);
      expect(node(RegExp('^All chats')), isSemantics(isSelected: true));
      expect(node('Chat 1'), isSemantics(isSelected: false));

      await tester.tap(find.bySemanticsLabel('New chat'));
      expect(opened, ['1', 'all', 'new']);
    });

    testWidgets('should say which chats work and which have a new reply', (
      tester,
    ) async {
      await connect(tester, [
        summary('0', title: 'رحلة إلى إسطنبول'),
        summary('1'),
      ]);
      await show(tester);
      stack.gatewayClient.emitEvent(
        ChatTurnEvent(
          conversationId: '0',
          status: ChatTurnStatus.started,
          timestamp: stack.clock.now(),
        ),
      );
      stack.gatewayClient.emitEvent(
        ChatIncomingMessageEvent(
          IncomingChatMessage(
            conversationId: '1',
            serverMessageId: 2,
            role: ChatMessageRole.assistant,
            content: 'Done',
            createdAt: stack.clock.now(),
          ),
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);

      expect(
        find.bySemanticsLabel('رحلة إلى إسطنبول, working'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Chat 1, new reply'), findsOneWidget);
      expect(find.bySemanticsLabel('All chats'), findsOneWidget);
    });

    testWidgets('should point to All chats for an unread Inbox', (
      tester,
    ) async {
      await connect(
        tester,
        const [],
        inbox: [
          InboxCard(
            cardId: 1,
            title: 'Backup',
            conversationId: null,
            content: 'Backup finished',
            createdAt: stack.clock.now(),
            isRead: false,
          ),
        ],
      );
      await show(tester);

      expect(find.bySemanticsLabel('All chats, something new'), findsOneWidget);
    });

    testWidgets('should remove a chat dropped on the X and fill its place', (
      tester,
    ) async {
      await connectMany(tester, 6);
      await show(tester);
      expect(remove, findsNothing);

      final gesture = await hold(tester, '1');
      expect(remove, findsOneWidget);
      await gesture.moveTo(tester.getCenter(remove) + const Offset(20, -20));
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(remove, findsNothing);
      expect(visible(tester), ['0', '2', '3', '4']);
      expect(opened, isEmpty);
    });

    testWidgets('should put a chat back that is dropped elsewhere', (
      tester,
    ) async {
      await connectMany(tester, 4);
      await show(tester);
      final place = tester.getCenter(circle('1'));

      final gesture = await hold(tester, '1');
      await gesture.moveBy(const Offset(40, -200));
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(remove, findsNothing);
      expect(visible(tester), ['0', '1', '2', '3']);
      expect(tester.getCenter(circle('1')), place);
    });

    testWidgets('should put a chat back when Android takes the touch away', (
      tester,
    ) async {
      await connectMany(tester, 2);
      await show(tester);

      final gesture = await hold(tester, '1');
      await gesture.cancel();
      await tester.pumpAndSettle();

      expect(remove, findsNothing);
      expect(visible(tester), ['0', '1']);
    });

    testWidgets('should start a new chat when the open one is removed', (
      tester,
    ) async {
      await connectMany(tester, 3);
      stack.controller.openConversation('0');
      await show(tester, animations: false);

      final gesture = await hold(tester, '0');
      await gesture.moveTo(tester.getCenter(remove));
      await gesture.up();
      await settleLiveStreams(tester);

      expect(opened, ['new']);
      expect(visible(tester), ['1', '2']);
    });

    testWidgets('should keep the X above the keyboard', (tester) async {
      await connectMany(tester, 1);
      await show(tester, keyboard: 300);

      final gesture = await hold(tester, '0');
      expect(tester.getBottomLeft(remove).dy, lessThan(844 - 300));
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('should let TalkBack remove a chat', (tester) async {
      await connectMany(tester, 2);
      await show(tester);

      tester.semantics.customAction(
        find.semantics.byLabel('Chat 0'),
        const CustomSemanticsAction(label: 'Remove from row'),
      );
      await tester.pumpAndSettle();

      expect(visible(tester), ['1']);
    });
  });
}
