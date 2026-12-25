import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/chat_fakes.dart';

void main() {
  final target = ChatGatewayTarget(
    relayUri: Uri.parse('ws://127.0.0.1:8080'),
    mailboxId: 'inbox-mailbox',
    deviceId: 'phone-a',
    deviceSecret: Uint8List(32),
    pluginPublicKey: Uint8List(32),
  );
  InboxCard card(int id, {String? thread}) => InboxCard(
    cardId: id,
    title: null,
    content: 'Delivery $id',
    createdAt: DateTime.utc(2026, 12, 12),
    isRead: thread != null,
    conversationId: thread,
  );

  group('ChatService Inbox', () {
    test(
      'should resume after a broken page without losing unchanged chats',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        final summary = ChatConversationSummary(
          conversationId: 'keep',
          createdAt: stack.clock.now(),
          updatedAt: stack.clock.now(),
        );
        stack.gatewayClient.onSync = (_, _, _, _) async => ChatSyncSnapshot(
          conversations: [summary],
          conversationCursor: 'a:1',
        );
        await stack.service.connect(target);
        stack.gatewayClient.onSync = (revision, cursor, _, continuation) async {
          expect(cursor, 'a:1');
          if (continuation != null) {
            throw const ChatGatewayUnavailableException('interrupted');
          }
          return ChatSyncSnapshot(
            conversations: const [],
            conversationCursor: 'a:2',
            inbox: [card(1)],
            inboxRevision: 1,
            continuation: 7,
          );
        };
        await expectLater(
          stack.service.syncConversations(),
          throwsA(isA<ChatGatewayUnavailableException>()),
        );
        expect(await stack.localStore.syncPosition(), (
          conversationCursor: 'a:1',
          inboxRevision: 1,
        ));
        stack.gatewayClient.onSync = (revision, cursor, _, continuation) async {
          expect((revision, cursor, continuation), (1, 'a:1', null));
          return ChatSyncSnapshot(
            conversations: const [],
            conversationCursor: 'a:2',
            resetConversations: false,
            inbox: [card(2)],
            inboxRevision: 2,
          );
        };
        await stack.service.syncConversations();
        expect(await stack.service.watchInbox().first, [card(1), card(2)]);
        expect((await stack.conversations.watchAll().first).single.id, 'keep');
      },
    );
    test('should preserve a newer thread link received during sync', () async {
      final stack = await TestChatStack.open();
      addTearDown(stack.dispose);
      await stack.service.connect(target);
      final pending = stack.gatewayClient.pendingSync =
          Completer<ChatSyncSnapshot>();
      final syncing = stack.service.syncConversations();
      final linked = card(6, thread: 'other-phone');
      final arrived = stack.service.watchInbox().firstWhere(
        (cards) => cards.contains(linked),
      );
      stack.gatewayClient.emitEvent(ChatInboxEvent(card: linked));
      await arrived;
      pending.complete(
        ChatSyncSnapshot(conversations: const [], inbox: [card(6), card(7)]),
      );
      await syncing;
      expect(await stack.service.watchInbox().first, [linked, card(7)]);
    });
    test(
      'should hold follow-ups until a rejected first reply succeeds',
      () async {
        final stack = await TestChatStack.open(
          sendError: const ChatSendRejectedException('Already linked'),
        );
        addTearDown(stack.dispose);
        await stack.localStore.upsertInboxCards([card(5)]);
        final reply = await stack.service.enqueueNewConversation(
          'First reply',
          inboxCardId: 5,
        );
        await stack.service.enqueueMessage(
          conversationId: reply.conversationId,
          rawText: 'Follow-up',
        );
        await stack.service.connect(target);
        await stack.service.flushOutbox();
        expect(stack.gatewayClient.sentMessages.single.inboxCardId, 5);
        stack.gatewayClient.sendError = null;
        await stack.service.retryOutboxMessage(reply.clientMessageId);
        expect(
          stack.gatewayClient.sentMessages.map((message) => message.text),
          ['First reply', 'First reply', 'Follow-up'],
        );
      },
    );
    test(
      'should flush offline reads and send the card ID only on the first reply',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        final first = card(8);
        await stack.localStore.upsertInboxCards([first]);
        await stack.service.markInboxRead(8);
        final reply = await stack.service.enqueueNewConversation(
          'Where?',
          inboxCardId: 8,
        );
        await stack.service.enqueueMessage(
          conversationId: reply.conversationId,
          rawText: 'Which door?',
        );
        expect(stack.gatewayClient.sentMessages, isEmpty);
        stack.gatewayClient.syncedInbox = [first, card(9)];
        await stack.service.connect(target);
        final cards = await stack.service.watchInbox().first;
        expect(cards, [card(8, thread: reply.conversationId), card(9)]);
        expect(stack.gatewayClient.readInboxThroughIds, [8]);
        expect(
          stack.gatewayClient.sentMessages.map(
            (message) => message.inboxCardId,
          ),
          [8, null],
        );
      },
    );

    test(
      'should reconcile a live arrival and retry a failed read on sync',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        await stack.service.connect(target);
        final arrival = stack.service.watchInbox().firstWhere(
          (cards) => cards.isNotEmpty,
        );
        stack.gatewayClient.emitEvent(ChatInboxEvent(card: card(11)));
        expect(await arrival, [card(11)]);
        stack.gatewayClient.readInboxError =
            const ChatGatewayUnavailableException('offline');
        await stack.service.markInboxRead(11);
        expect(await stack.localStore.pendingInboxRead(), 11);
        stack.gatewayClient
          ..readInboxError = null
          ..syncedInbox = [card(11), card(12)];
        await stack.service.syncConversations();
        expect(await stack.localStore.pendingInboxRead(), isNull);
        expect(stack.gatewayClient.readInboxThroughIds, [11, 11]);
        expect(
          (await stack.service.watchInbox().first).map((card) => card.isRead),
          [true, false],
        );
      },
    );

    test(
      'should preserve a draft if another device has already started a thread',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        stack.controller.openInboxCard(card(2));
        await stack.localStore.upsertInboxCards([card(2, thread: 'remote')]);
        expect(await stack.controller.submitMessage('Hello'), isFalse);
        expect(stack.controller.composerError, contains('Inbox'));
        expect(await stack.outbox.listNextPending(), isEmpty);
        expect(await stack.conversations.watchAll().first, isEmpty);
      },
    );
  });
}
