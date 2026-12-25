import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/chat/data/random_chat_id_generator.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_history_fingerprint.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:apollo/shared/crypto/cryptography_sha256_digest.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/chat_fakes.dart';
import '../../support/pairing_fakes.dart';

ChatGatewayTarget _buildTarget() {
  final gateway = buildTestPairedGateway();
  return ChatGatewayTarget(
    relayUri: gateway.relayUri,
    mailboxId: gateway.mailboxId,
    deviceId: gateway.deviceId,
    deviceSecret: gateway.deviceSecret,
    pluginPublicKey: gateway.pluginPublicKey,
  );
}

void main() {
  group('RandomChatIdGenerator', () {
    test(
      'should generate valid unique UUIDv4 conversation and message IDs',
      () {
        final generator = RandomChatIdGenerator(random: Random(42));
        final uuidPattern = RegExp(
          '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-'
          r'[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        );

        final ids = <String>{};
        for (var i = 0; i < 20; i++) {
          final convId = generator.nextConversationId();
          final msgId = generator.nextClientMessageId();
          expect(uuidPattern.hasMatch(convId), isTrue);
          expect(uuidPattern.hasMatch(msgId), isTrue);
          expect(validateConversationId(convId), equals(convId));
          expect(validateClientMessageId(msgId), equals(msgId));
          ids
            ..add(convId)
            ..add(msgId);
        }
        expect(ids.length, equals(40));
      },
    );
  });

  group('Message search', () {
    late TestChatStack stack;

    IncomingChatMessage message(int id) => IncomingChatMessage(
      conversationId: 'lease',
      serverMessageId: id,
      role: ChatMessageRole.assistant,
      content: 'Notice $id',
      createdAt: DateTime.utc(2026).add(Duration(minutes: id)),
    );

    MessageMatch match(int id) => MessageMatch(
      conversationId: 'lease',
      messageId: id,
      role: ChatMessageRole.assistant,
      sentAt: DateTime.utc(2026).add(Duration(minutes: id)),
      matchCount: 1,
      snippet: [
        const SnippetPart('Notice', isMatch: true),
        SnippetPart(' $id'),
      ],
    );

    setUp(() async {
      stack = await TestChatStack.open();
    });
    tearDown(() => stack.dispose());

    test('should search all of history while Hermes is connected', () async {
      await stack.messages.upsert(message(9));
      stack.gatewayClient.onSearch = (_, _) =>
          (matches: [match(3)], hasMore: false);
      await stack.service.connect(_buildTarget());

      final result = await stack.service.searchMessages('notice');

      expect(result.reach, MessageSearchReach.everything);
      expect(result.matches, [match(3)]);
    });

    test('should search this device while Hermes is offline', () async {
      await stack.messages.upsert(message(9));

      final result = await stack.service.searchMessages('notice');

      expect(result.reach, MessageSearchReach.deviceOnly);
      expect(result.matches, [match(9)]);
      expect(stack.gatewayClient.searchQueries, isEmpty);
    });

    test('should search this device when Hermes cannot search', () async {
      await stack.service.connect(_buildTarget());
      await stack.messages.upsert(message(9));
      stack.gatewayClient.searchError = const ChatGatewayUnavailableException(
        'Method not found',
      );

      final result = await stack.service.searchMessages('notice');

      expect(result.reach, MessageSearchReach.deviceOnly);
      expect(result.matches, [match(9)]);
    });

    test('should continue from the oldest match shown', () async {
      await stack.service.connect(_buildTarget());
      stack.gatewayClient.onSearch = (_, beforeId) => beforeId == null
          ? (matches: [match(9), match(7)], hasMore: true)
          : (matches: [match(3)], hasMore: false);

      final first = await stack.service.searchMessages('notice');
      final all = await stack.service.searchOlderMessages(
        'notice',
        shown: first.matches,
      );

      expect(first.reach, MessageSearchReach.hasMore);
      expect(all.reach, MessageSearchReach.everything);
      expect(all.matches, [match(9), match(7), match(3)]);
      expect(stack.gatewayClient.searchQueries, [
        ('notice', null),
        ('notice', 7),
      ]);
    });

    test('should keep shown matches when older ones fail', () async {
      await stack.service.connect(_buildTarget());
      stack.gatewayClient.searchError = const ChatGatewayUnavailableException(
        'Relay closed',
      );

      final result = await stack.service.searchOlderMessages(
        'notice',
        shown: [match(9)],
      );

      expect(result.reach, MessageSearchReach.interrupted);
      expect(result.matches, [match(9)]);
    });
  });

  group('Message window', () {
    late TestChatStack stack;
    late int newest;

    IncomingChatMessage message(int id, {String? content}) =>
        IncomingChatMessage(
          conversationId: 'lease',
          serverMessageId: id,
          role: ChatMessageRole.assistant,
          content: content ?? 'Notice $id',
          createdAt: DateTime.utc(2026).add(Duration(minutes: id)),
        );

    List<IncomingChatMessage> range(int first, int last) => [
      for (var id = first; id <= last; id++) message(id),
    ];

    List<int> ids(int first, int last) => [
      for (var id = first; id <= last; id++) id,
    ];

    List<int?> idsOf(Iterable<ChatMessage> messages) =>
        messages.map((item) => item.serverMessageId).toList();

    MessageWindow fetchedWindow(int first, int last) => MessageWindow(
      messages: [for (final item in range(first, last)) item.toMessage()],
      fetched: range(first, last),
      hasOlder: true,
      hasNewer: true,
    );

    MessageWindow newestWindow(int first, int last) => MessageWindow(
      messages: [for (final item in range(first, last)) item.toMessage()],
      hasOlder: true,
    );

    Future<List<ChatMessage>> saved() =>
        stack.messages.listByConversation('lease');

    Future<ChatHistoryPage> serve(RecordedHistoryFetch request) async {
      final limit = request.limit!;
      final after = request.afterId;
      final before = request.beforeId ?? newest + 1;
      final first = after == null ? max(1, before - limit) : after + 1;
      final last = after == null ? before - 1 : min(newest, after + limit);
      return ChatHistoryPage(
        conversationId: 'lease',
        unchanged: false,
        messages: range(first, last),
        hasMore: after == null ? first > 1 : last < newest,
        fingerprint: 'v2:$first',
      );
    }

    void serveReplacing(IncomingChatMessage? Function(int id) replacement) {
      stack.gatewayClient.onFetchHistory = (request) async {
        final page = await serve(request);
        return ChatHistoryPage(
          conversationId: 'lease',
          unchanged: false,
          messages: [
            for (final item in page.messages)
              ?replacement(item.serverMessageId!),
          ],
          hasMore: page.hasMore,
          fingerprint: page.fingerprint,
        );
      };
    }

    void duringNextFetch(Future<void> Function() action) {
      stack.gatewayClient.onFetchHistory = (request) async {
        stack.gatewayClient.onFetchHistory = serve;
        final page = await serve(request);
        await action();
        await pumpEventQueue();
        return page;
      };
    }

    void failHistory(ChatException error) {
      stack.gatewayClient
        ..onFetchHistory = null
        ..historyError = error;
    }

    setUp(() async {
      newest = 3000;
      stack = await TestChatStack.open();
      await stack.service.connect(_buildTarget());
      stack.gatewayClient.onFetchHistory = serve;
    });
    tearDown(() => stack.dispose());

    test('should open 2,000 messages back with two small requests', () async {
      await stack.messages.upsertAll(range(990, 1010));

      final window = await stack.service.openWindowAround('lease', 1000);

      expect(window, fetchedWindow(976, 1025));
      expect(stack.gatewayClient.historyRequests, const [
        RecordedHistoryFetch(
          conversationId: 'lease',
          beforeId: 1001,
          limit: 25,
        ),
        RecordedHistoryFetch(conversationId: 'lease', afterId: 1000, limit: 25),
      ]);
      expect(idsOf(await saved()), ids(990, 1010));
    });

    test('should extend both ways without saving a part of history', () async {
      await stack.messages.upsertAll(range(1040, 1060));

      final opened = await stack.service.openWindowAround('lease', 1000);
      final older = await stack.service.extendOlder('lease', opened!);
      final both = await stack.service.extendNewer('lease', older);

      expect(both, fetchedWindow(926, 1075));
      expect(idsOf(await saved()), ids(1040, 1060));
    });

    test('should stop at the first message of the chat', () async {
      final opened = await stack.service.openWindowAround('lease', 40);
      final complete = await stack.service.extendOlder('lease', opened!);
      final again = await stack.service.extendOlder('lease', complete);

      expect(idsOf(complete.messages), ids(1, 65));
      expect(complete.hasOlder, isFalse);
      expect(again, same(complete));
    });

    test('should save the whole window over a hole in saved history once '
        'Hermes has nothing newer', () async {
      await stack.messages.upsertAll([
        ...range(990, 1010),
        message(1060, content: 'Outdated'),
      ]);
      newest = 1060;

      final opened = await stack.service.openWindowAround('lease', 1000);
      final complete = await stack.service.extendNewer('lease', opened!);

      final messages = await saved();
      expect(complete, newestWindow(976, 1060));
      expect(idsOf(messages), ids(976, 1060));
      expect(messages.last.content, 'Notice 1060');
    });

    test('should open at the newest message far from what is saved', () async {
      await stack.messages.upsertAll(range(1, 50));

      final window = await stack.service.openWindowAround('lease', 2990);

      expect(window, newestWindow(2966, 3000));
      expect(idsOf(await saved()), [...ids(1, 50), ...ids(2966, 3000)]);
    });

    test('should reach the newest message when nothing follows the '
        'window', () async {
      final opened = await stack.service.openWindowAround('lease', 1000);
      newest = 1025;

      final complete = await stack.service.extendNewer('lease', opened!);

      expect(complete, newestWindow(976, 1025));
      expect(idsOf(await saved()), ids(976, 1025));
    });

    test('should load only older messages after reaching the newest', () async {
      newest = 1060;
      final opened = await stack.service.openWindowAround('lease', 1000);
      await stack.service.extendNewer('lease', opened!);

      await stack.service.loadOlderHistory('lease');

      expect(
        stack.gatewayClient.historyRequests.last,
        const RecordedHistoryFetch(
          conversationId: 'lease',
          beforeId: 976,
          limit: 50,
        ),
      );
      expect(idsOf(await saved()), ids(926, 1060));
    });

    test('should remove queued copies of messages Hermes merged in an earlier '
        'page', () async {
      await stack.messages.upsert(
        IncomingChatMessage(
          conversationId: 'lease',
          clientMessageId: 'queued',
          role: ChatMessageRole.user,
          content: 'And the deposit?',
          createdAt: DateTime.utc(2026),
        ),
      );
      final merged = IncomingChatMessage(
        conversationId: 'lease',
        serverMessageId: 1030,
        clientMessageId: 'first',
        mergedClientMessageIds: const ['first', 'queued'],
        role: ChatMessageRole.user,
        content: 'When does it end?\nAnd the deposit?',
        createdAt: DateTime.utc(2026, 1, 2),
      );
      newest = 1100;
      serveReplacing((id) => id == 1030 ? merged : message(id));

      final opened = await stack.service.openWindowAround('lease', 1000);
      final between = await stack.service.extendNewer('lease', opened!);
      final complete = await stack.service.extendNewer('lease', between);

      expect(complete.hasNewer, isFalse);
      expect(idsOf(await saved()), ids(976, 1100));
    });

    test('should wait for only one page of a chat that is catching '
        'up', () async {
      await stack.messages.upsertAll(range(1010, 1060));
      stack.gatewayClient.syncedConversations = [
        ChatConversationSummary(
          conversationId: 'lease',
          title: 'Lease',
          latestMessageId: 3000,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026, 12),
        ),
      ];
      final firstPage = Completer<void>();
      final secondPage = Completer<void>();
      stack.gatewayClient.onFetchHistory = (request) async {
        if (request.afterId == 1060) await firstPage.future;
        if (request.afterId == 1110) await secondPage.future;
        return await serve(request);
      };
      await stack.service.syncConversations();
      await pumpEventQueue();

      final opening = stack.service.openWindowAround('lease', 1000);
      firstPage.complete();

      expect(await opening, fetchedWindow(976, 1025));
      expect(idsOf(await saved()), ids(1010, 1110));
      secondPage.complete();
      await stack.service.waitForBackgroundSync();
      expect(idsOf(await saved()), ids(1010, 3000));
    });

    test('should open and extend from saved messages while offline', () async {
      await stack.messages.upsertAll(range(2801, 3000));
      await stack.service.disconnect();

      final opened = await stack.service.openWindowAround('lease', 2900);
      final older = await stack.service.extendOlder('lease', opened!);
      final newer = await stack.service.extendNewer('lease', older);
      final complete = await stack.service.extendNewer('lease', newer);

      final messages = await saved();
      expect(
        opened,
        MessageWindow(
          messages: messages.sublist(75, 125),
          hasOlder: true,
          hasNewer: true,
        ),
      );
      expect(
        newer,
        MessageWindow(
          messages: messages.sublist(25, 175),
          hasOlder: true,
          hasNewer: true,
        ),
      );
      expect(
        complete,
        MessageWindow(messages: messages.sublist(25), hasOlder: true),
      );
      expect(stack.gatewayClient.historyRequests, isEmpty);
    });

    test('should continue from Hermes once connected again', () async {
      await stack.messages.upsertAll(range(976, 1040));
      await stack.service.disconnect();
      final opened = await stack.service.openWindowAround('lease', 1000);
      stack.gatewayClient.syncedConversations = [
        ChatConversationSummary(
          conversationId: 'lease',
          title: 'Lease',
          latestMessageId: 1040,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026, 12),
        ),
      ];
      await stack.service.connect(_buildTarget());
      newest = 1060;

      final complete = await stack.service.extendNewer('lease', opened!);

      expect(idsOf(complete.messages), ids(976, 1060));
      expect(complete.hasNewer, isFalse);
      expect(idsOf(await saved()), ids(976, 1060));
      expect(stack.service.historyStates['lease'], isNull);
    });

    test('should use only saved messages when half of the window cannot be '
        'fetched', () async {
      await stack.messages.upsertAll(range(995, 1005));
      stack.gatewayClient.onFetchHistory = (request) async {
        if (request.afterId == null) return await serve(request);
        throw const ChatGatewayUnavailableException('Relay closed');
      };

      final window = await stack.service.openWindowAround('lease', 1000);

      expect(window, MessageWindow(messages: await saved(), hasOlder: true));
    });

    test('should not open a saved message that Hermes no longer has', () async {
      await stack.messages.upsertAll(range(976, 1025));
      serveReplacing((id) => id == 1000 ? null : message(id));

      expect(await stack.service.openWindowAround('lease', 1000), isNull);
    });

    test('should not open a chat that Hermes no longer has', () async {
      await stack.messages.upsertAll(range(976, 1025));
      failHistory(const ChatConversationNotFoundException('Gone'));

      expect(await stack.service.openWindowAround('lease', 1000), isNull);
    });

    test('should not open an unsaved message when loading fails', () async {
      failHistory(const ChatGatewayUnavailableException('Relay closed'));

      expect(await stack.service.openWindowAround('lease', 1000), isNull);
    });

    test('should keep a fetched window when loading fails', () async {
      await stack.messages.upsertAll(range(901, 1100));
      final opened = await stack.service.openWindowAround('lease', 1000);
      failHistory(const ChatGatewayUnavailableException('Relay closed'));

      final older = await stack.service.extendOlder('lease', opened!);
      final newer = await stack.service.extendNewer('lease', opened);

      expect(older, same(opened));
      expect(newer, same(opened));
    });

    test('should keep the window when the connection is replaced while '
        'loading', () async {
      newest = 1060;
      final opened = await stack.service.openWindowAround('lease', 1000);
      duringNextFetch(() async {
        await stack.service.disconnect();
        await stack.service.connect(_buildTarget());
      });

      final extended = await stack.service.extendNewer('lease', opened!);

      expect(extended, same(opened));
      expect(await saved(), isEmpty);
    });

    test('should not bring back a chat deleted while loading', () async {
      newest = 1060;
      final opened = await stack.service.openWindowAround('lease', 1000);
      duringNextFetch(() async {
        await stack.service.deleteConversation('lease');
      });

      final extended = await stack.service.extendNewer('lease', opened!);

      expect(extended, same(opened));
      expect(await stack.conversations.findById('lease'), isNull);
    });

    test('should keep messages that arrive or change while loading the newest '
        'page', () async {
      newest = 1060;
      final opened = await stack.service.openWindowAround('lease', 1000);
      duringNextFetch(() async {
        stack.gatewayClient
          ..emitEvent(
            ChatIncomingMessageEvent(message(1058, content: 'Edited')),
          )
          ..emitEvent(ChatIncomingMessageEvent(message(1061)));
      });

      final complete = await stack.service.extendNewer('lease', opened!);

      final messages = await saved();
      expect(complete, newestWindow(976, 1060));
      expect(idsOf(messages), ids(976, 1061));
      expect(messages[82].content, 'Edited');
    });
  });

  group('mergeConversationTimeline', () {
    test('should omit outbox rows whose clientMessageId already appears in '
        'persisted messages', () {
      final ts = DateTime.utc(2026, 12, 10, 19);
      final persisted = ChatMessage(
        localId: 1,
        conversationId: 'conv-1',
        serverMessageId: 1,
        clientMessageId: 'msg-1',
        role: ChatMessageRole.user,
        content: 'Already synced',
        createdAt: ts,
      );
      final duplicateOutbox = OutboxMessage(
        clientMessageId: 'msg-1',
        conversationId: 'conv-1',
        text: 'Already synced',
        createdAt: ts,
        updatedAt: ts,
      );
      final stillQueued = OutboxMessage(
        clientMessageId: 'msg-2',
        conversationId: 'conv-1',
        text: 'Still pending',
        createdAt: ts.add(const Duration(seconds: 5)),
        updatedAt: ts.add(const Duration(seconds: 5)),
      );

      final timeline = mergeConversationTimeline(
        messages: [persisted],
        outbox: [duplicateOutbox, stillQueued],
      );

      expect(
        timeline,
        equals([
          PersistedMessageEntry(persisted),
          OutboxMessageEntry(stillQueued),
        ]),
      );
    });
  });

  group('Shared conversation reads', () {
    late TestChatStack stack;
    setUp(() async {
      stack = await TestChatStack.open();
      addTearDown(stack.dispose);
    });

    ChatConversationSummary summary(int? read) => ChatConversationSummary(
      conversationId: 'trip',
      latestMessageId: 12,
      lastReadMessageId: read,
      createdAt: stack.clock.now(),
      updatedAt: stack.clock.now(),
    );

    test(
      'should send an offline read once and adopt a later remote read',
      () async {
        await stack.localStore.reconcileSyncedConversations([summary(null)]);
        await stack.service.markRead('trip', 7);
        expect(stack.gatewayClient.conversationReads, isEmpty);
        stack.gatewayClient.syncedConversations = [summary(5)];
        await stack.service.connect(_buildTarget());
        expect(
          (await stack.conversations.findById('trip'))!.lastReadMessageId,
          7,
        );
        stack.gatewayClient.syncedConversations = [summary(12)];
        await stack.service.syncConversations();
        expect(
          (await stack.conversations.findById('trip'))!.hasUnread,
          isFalse,
        );
        expect(stack.gatewayClient.conversationReads, [
          (conversationId: 'trip', throughId: 7),
        ]);
      },
    );

    test(
      'should recover a failed read on sync without reading a newer reply',
      () async {
        stack.gatewayClient.syncedConversations = [summary(5)];
        await stack.service.connect(_buildTarget());
        stack.gatewayClient.readConversationError =
            const ChatGatewayUnavailableException('offline');
        await stack.service.markRead('trip', 8);
        stack.gatewayClient.readConversationError = null;
        await stack.service.syncConversations();
        expect(
          stack.gatewayClient.conversationReads.map((read) => read.throughId),
          [8, 8],
        );
        expect((await stack.conversations.findById('trip'))!.hasUnread, isTrue);
      },
    );

    test('should retry only the furthest read while still connected', () async {
      stack.gatewayClient.syncedConversations = [summary(5)];
      await stack.service.connect(_buildTarget());
      stack.gatewayClient.readConversationError =
          const ChatGatewayUnavailableException('busy');
      await stack.service.markRead('trip', 7);
      await stack.service.markRead('trip', 9);
      stack.gatewayClient.readConversationError = null;
      stack.delayScheduler.fireNext();
      await Future<void>.delayed(Duration.zero);

      expect(stack.gatewayClient.conversationReads, [
        (conversationId: 'trip', throughId: 7),
        (conversationId: 'trip', throughId: 9),
        (conversationId: 'trip', throughId: 9),
      ]);
      expect((await stack.conversations.findById('trip'))!.hasUnread, isTrue);
      expect(stack.delayScheduler.pending, isEmpty);
    });

    test('should stop retrying when another device reads further', () async {
      stack.gatewayClient.syncedConversations = [summary(5)];
      await stack.service.connect(_buildTarget());
      stack.gatewayClient.readConversationError =
          const ChatGatewayUnavailableException('busy');
      await stack.service.markRead('trip', 7);
      final retry = stack.delayScheduler.pending.single;
      final read = stack.service.readPositions.firstWhere(
        (p) => p['trip'] == 12,
      );
      stack.gatewayClient.emitEvent(
        const ChatConversationReadEvent(conversationId: 'trip', throughId: 12),
      );
      await read;
      retry.callback();

      expect(stack.gatewayClient.conversationReads, [
        (conversationId: 'trip', throughId: 7),
      ]);
      expect(stack.delayScheduler.pending, isEmpty);
      expect((await stack.conversations.findById('trip'))!.hasUnread, isFalse);
    });

    test('should never send a pending read to a replacement gateway', () async {
      stack.gatewayClient.syncedConversations = [summary(5)];
      await stack.service.connect(_buildTarget());
      stack.gatewayClient.readConversationError =
          const ChatGatewayUnavailableException('busy');
      await stack.service.markRead('trip', 8);
      final retry = stack.delayScheduler.pending.single;
      await stack.service.disconnect();
      await stack.service.clearAllLocalData();
      stack.gatewayClient
        ..readConversationError = null
        ..syncedConversations = [summary(null)];
      await stack.service.connect(_buildTarget());
      retry.callback();

      expect(stack.gatewayClient.conversationReads, [
        (conversationId: 'trip', throughId: 8),
      ]);
      expect((await stack.conversations.findById('trip'))!.hasUnread, isTrue);
    });

    test(
      'should keep a live read that arrives before the first summary',
      () async {
        await stack.service.connect(_buildTarget());
        final pending = stack.gatewayClient.pendingSync =
            Completer<ChatSyncSnapshot>();
        final syncing = stack.service.syncConversations();
        final arrived = stack.service.watchRecordedMessages().first;
        stack.gatewayClient
          ..emitEvent(
            const ChatConversationReadEvent(
              conversationId: 'trip',
              throughId: 12,
            ),
          )
          ..emitEvent(
            const ChatConversationReadEvent(
              conversationId: 'trip',
              throughId: 6,
            ),
          )
          ..emitEvent(
            ChatIncomingMessageEvent(
              IncomingChatMessage(
                conversationId: 'other',
                serverMessageId: 13,
                role: ChatMessageRole.assistant,
                content: 'New reply',
                createdAt: stack.clock.now(),
              ),
            ),
          );
        await arrived;
        pending.complete(ChatSyncSnapshot(conversations: [summary(3)]));
        await syncing;
        expect(
          (await stack.conversations.findById('trip'))!.lastReadMessageId,
          12,
        );
        expect(
          (await stack.conversations.findById('other'))!.hasUnread,
          isTrue,
        );
        expect(stack.gatewayClient.conversationReads, isEmpty);
      },
    );
  });

  group('Chat reconnect', () {
    test(
      'should catch up on remote reads after an external reconnect',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        ChatConversationSummary summary(int? read) => ChatConversationSummary(
          conversationId: 'train',
          latestMessageId: 45,
          lastReadMessageId: read,
          createdAt: stack.clock.now(),
          updatedAt: stack.clock.now(),
        );
        stack.gatewayClient.syncedConversations = [summary(null)];
        await stack.service.connect(_buildTarget());
        final next = stack.service
            .watchConversation('train')
            .firstWhere((c) => c?.hasUnread == false);
        stack.gatewayClient
          ..emitConnectionState(ChatGatewayConnectionState.disconnected)
          ..syncedConversations = [summary(45)]
          ..emitConnectionState(ChatGatewayConnectionState.connected);
        expect((await next)!.lastReadMessageId, 45);
        expect(stack.gatewayClient.conversationReads, isEmpty);
      },
    );
  });

  group('Screen requests', () {
    late TestChatStack stack;
    setUp(() async {
      stack = await TestChatStack.open();
      addTearDown(stack.dispose);
      await stack.service.connect(_buildTarget());
    });

    test('should reach current listeners and never late ones', () async {
      final early = <ChatPhoneRequestEvent>[];
      final late = <ChatPhoneRequestEvent>[];
      const first = ChatScreenRequestEvent(
        requestId: 'look-1',
        conversationId: 'trip',
      );
      const second = ChatPhoneActionEvent(
        requestId: 'action-1',
        conversationId: 'trip',
        action: PressKeyAction(PhoneKey.back),
      );
      final earlySub = stack.service.phoneRequests.listen(early.add);
      addTearDown(earlySub.cancel);
      stack.gatewayClient.emitEvent(first);
      await pumpEventQueue();

      final lateSub = stack.service.phoneRequests.listen(late.add);
      addTearDown(lateSub.cancel);
      stack.gatewayClient.emitEvent(second);
      await pumpEventQueue();

      expect(early, [first, second]);
      expect(late, [second]);
    });

    test('should report whether Hermes accepted the answer', () async {
      final screen = (
        image: Uint8List.fromList([1, 2]),
        app: 'Chrome',
        elements: null,
      );

      expect(await stack.service.shareScreen('look-1', screen), isTrue);
      stack.gatewayClient.screenAccepted = false;
      expect(
        await stack.service.refuseScreen(
          'look-2',
          ScreenCaptureFailure.blocked,
        ),
        isFalse,
      );

      expect(stack.gatewayClient.sharedScreens, [
        (requestId: 'look-1', screen: screen),
      ]);
      expect(stack.gatewayClient.refusedScreens, [
        (requestId: 'look-2', reason: ScreenCaptureFailure.blocked),
      ]);
    });

    test('should not retry a picture after the connection drops', () async {
      stack.gatewayClient.screenError = const ChatGatewayUnavailableException(
        'Connection lost',
      );

      await expectLater(
        stack.service.shareScreen('look-1', (
          image: Uint8List.fromList([1, 2]),
          app: null,
          elements: null,
        )),
        throwsA(isA<ChatGatewayUnavailableException>()),
      );
      stack.gatewayClient
        ..screenError = null
        ..emitConnectionState(ChatGatewayConnectionState.disconnected)
        ..emitConnectionState(ChatGatewayConnectionState.connected);
      await pumpEventQueue();

      expect(stack.gatewayClient.sharedScreens, hasLength(1));
      expect(await stack.outbox.watchAll().first, isEmpty);
    });
  });

  group('Pending follow-ups', () {
    test(
      'should keep a retried steer out of history until Hermes injects it',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        await stack.service.connect(_buildTarget());
        final item = await stack.service.enqueueMessage(
          conversationId: 'trip',
          rawText: 'Direct only',
        );
        stack.gatewayClient.onSendMessage = (request) async => ChatSendReceipt(
          conversationId: request.conversationId,
          clientMessageId: request.clientMessageId,
          deduplicated: true,
          pending: true,
        );
        await stack.service.dispatchOutboxMessage(item);
        final pending = PendingChatMessage(
          conversationId: 'trip',
          clientMessageId: item.clientMessageId,
          text: item.text,
          isQueued: false,
        );
        final added = stack.service.pendingChanges.first;
        stack.gatewayClient.emitEvent(ChatPendingMessageEvent(pending));
        await added;
        expect(stack.service.pendingMessages('trip'), [pending]);
        expect(await stack.outbox.watchAll().first, isEmpty);
        expect(await stack.messages.listByConversation('trip'), isEmpty);
        final recorded = stack.service.watchRecordedMessages().first;
        stack.gatewayClient.emitEvent(
          ChatIncomingMessageEvent(
            IncomingChatMessage(
              conversationId: 'trip',
              clientMessageId: item.clientMessageId,
              role: ChatMessageRole.user,
              content: item.text,
              createdAt: stack.clock.now(),
            ),
          ),
        );
        expect((await recorded).content, 'Direct only');
        expect(stack.service.pendingMessages('trip'), isEmpty);
      },
    );
  });

  group('Chat attachments', () {
    test('should keep files available to retry when a duplicate receipt '
        'omits their metadata', () async {
      final stack = await TestChatStack.open();
      addTearDown(stack.dispose);
      await stack.service.connect(_buildTarget());
      stack.gatewayClient.onSendMessage = (request) async => ChatSendReceipt(
        conversationId: request.conversationId,
        clientMessageId: request.clientMessageId,
        deduplicated: true,
      );
      final queued = await stack.service.enqueueNewConversation(
        '',
        attachments: [
          OutgoingAttachment(
            name: 'file',
            mimeType: 'text/plain',
            bytes: Uint8List.fromList([97]),
          ),
        ],
      );

      await stack.service.dispatchOutboxMessage(queued);

      final failed = await stack.outbox.findByClientMessageId(
        queued.clientMessageId,
      );
      expect(failed?.status, OutboxMessageStatus.failed);
      expect(failed?.attachments, queued.attachments);
      expect(
        await stack.messages.listByConversation(queued.conversationId),
        isEmpty,
      );
    });

    const photo = ChatAttachment(
      id: '0123456789abcdef0123456789abcdef',
      name: 'café.png',
      mimeType: 'image/png',
      sizeBytes: 3,
    );
    test('should retry a rejected file without losing its bytes or ID and '
        'resolve a duplicate receipt to a downloadable file', () async {
      final stack = await TestChatStack.open(
        sendError: const ChatSendRejectedException('refused'),
      );
      addTearDown(stack.dispose);
      await stack.service.connect(_buildTarget());
      final upload = OutgoingAttachment(
        name: photo.name,
        mimeType: photo.mimeType,
        bytes: Uint8List.fromList([0, 255, 128]),
      );
      expect(
        await stack.controller.submitMessage('', attachments: [upload]),
        isTrue,
      );
      await stack.service.waitForOutboxFlush();
      final failed = await stack.outbox.findByClientMessageId('msg-1');
      expect(failed?.status, OutboxMessageStatus.failed);
      expect(failed?.attachments, [upload]);
      expect(stack.gatewayClient.resumedUploads, isEmpty);
      stack.gatewayClient
        ..sendError = null
        ..downloads[photo.id] = upload.bytes
        ..onSendMessage = (request) async => ChatSendReceipt(
          conversationId: request.conversationId,
          clientMessageId: request.clientMessageId,
          deduplicated: true,
          attachments: const [photo],
        );

      await stack.controller.retryOutboxMessage('msg-1');

      final expected = RecordedChatSend(
        conversationId: 'conv-1',
        clientMessageId: 'msg-1',
        text: '',
        attachments: [upload],
      );
      expect(stack.gatewayClient.sentMessages, [expected, expected]);
      expect(stack.gatewayClient.resumedUploads, ['msg-1']);
      expect(await stack.outbox.findByClientMessageId('msg-1'), isNull);
      final stored = await stack.messages.listByConversation('conv-1');
      expect(stored.single.attachments, const [photo]);
      expect(
        await stack.controller.downloadAttachment(
          stored.single.attachments.single,
        ),
        [0, 255, 128],
      );
    });

    test('should accept the maximum file count at the byte limit and '
        'reject one extra byte before creating a thread', () async {
      final stack = await TestChatStack.open();
      addTearDown(stack.dispose);
      final small = OutgoingAttachment(
        name: 'a',
        mimeType: 'text/plain',
        bytes: Uint8List(1),
      );
      final files = List.filled(maxAttachmentCount, small);
      const limit = maxAttachmentBytes - (maxAttachmentCount - 1);
      files[0] = OutgoingAttachment(
        name: 'b',
        mimeType: 'application/octet-stream',
        bytes: Uint8List(limit + 1),
      );
      expect(
        await stack.controller.submitMessage('caption', attachments: files),
        isFalse,
      );
      expect(stack.controller.composerError, isNotNull);
      expect(await stack.conversations.watchAll().first, isEmpty);
      files[0] = OutgoingAttachment(
        name: 'b',
        mimeType: 'application/octet-stream',
        bytes: Uint8List.sublistView(files.first.bytes, 0, limit),
      );
      expect(
        await stack.controller.submitMessage('caption', attachments: files),
        isTrue,
      );
      expect(stack.controller.composerError, isNull);
    });

    test('should reject empty files, invalid paths, MIME and excessive counts '
        'before they reach the outbox', () async {
      final stack = await TestChatStack.open();
      addTearDown(stack.dispose);
      final upload = OutgoingAttachment(
        name: photo.name,
        mimeType: photo.mimeType,
        bytes: Uint8List.fromList([0, 255, 128]),
      );
      for (final files in [
        [
          OutgoingAttachment(
            name: 'empty',
            mimeType: 'text/plain',
            bytes: Uint8List(0),
          ),
        ],
        [
          OutgoingAttachment(
            name: '../file',
            mimeType: 'text/plain',
            bytes: upload.bytes,
          ),
        ],
        [OutgoingAttachment(name: 'a', mimeType: 'x/\n', bytes: upload.bytes)],
        [
          OutgoingAttachment(
            name: 'é' * 128,
            mimeType: 'text/plain',
            bytes: upload.bytes,
          ),
        ],
        List.filled(maxAttachmentCount + 1, upload),
      ]) {
        expect(
          await stack.controller.submitMessage('hello', attachments: files),
          isFalse,
        );
      }
      expect(await stack.outbox.watchAll().first, isEmpty);
    });
  });

  group('ChatService', () {
    test(
      'should enqueue with client-generated IDs, dispatch over gateway, track '
      'turn activity, and reconcile incoming messages',
      () async {
        final stack = TestChatStack.create();
        addTearDown(stack.dispose);

        await stack.service.connect(_buildTarget());
        final turnSequence = expectLater(
          stack.service.watchActiveTurnConversations(),
          emitsInOrder([
            {'conv-1'},
            <String>{},
          ]),
        );

        final queued = await stack.service.enqueueNewConversation(
          'Plan dinner on Saturday 🍝',
        );
        await stack.service.dispatchOutboxMessage(queued);
        expect(
          stack.gatewayClient.sentMessages,
          equals(const [
            RecordedChatSend(
              conversationId: 'conv-1',
              clientMessageId: 'msg-1',
              text: 'Plan dinner on Saturday 🍝',
            ),
          ]),
        );

        stack.clock.advance(const Duration(seconds: 2));
        final userTime = stack.clock.now();
        final assistantTime = userTime.add(const Duration(seconds: 1));
        stack.gatewayClient
          ..emitEvent(
            ChatTurnEvent(
              conversationId: 'conv-1',
              status: ChatTurnStatus.started,
              timestamp: userTime,
              clientMessageId: 'msg-1',
            ),
          )
          ..emitEvent(
            ChatIncomingMessageEvent(
              IncomingChatMessage(
                conversationId: 'conv-1',
                serverMessageId: 1,
                clientMessageId: 'msg-1',
                role: ChatMessageRole.user,
                content: 'Plan dinner on Saturday 🍝',
                createdAt: userTime,
              ),
            ),
          )
          ..emitEvent(
            ChatIncomingMessageEvent(
              IncomingChatMessage(
                conversationId: 'conv-1',
                serverMessageId: 2,
                role: ChatMessageRole.assistant,
                content: 'Three great pasta spots nearby.',
                createdAt: assistantTime,
              ),
            ),
          )
          ..emitEvent(
            ChatTurnEvent(
              conversationId: 'conv-1',
              status: ChatTurnStatus.finished,
              timestamp: userTime.add(const Duration(seconds: 2)),
              clientMessageId: 'msg-1',
            ),
          );

        await turnSequence;

        expect(await stack.outbox.findByClientMessageId('msg-1'), isNull);
        final storedMessages = await stack.messages.listByConversation(
          'conv-1',
        );
        expect(
          storedMessages,
          equals([
            ChatMessage(
              localId: storedMessages[0].localId,
              conversationId: 'conv-1',
              serverMessageId: 1,
              clientMessageId: 'msg-1',
              role: ChatMessageRole.user,
              content: 'Plan dinner on Saturday 🍝',
              createdAt: userTime,
            ),
            ChatMessage(
              localId: storedMessages[1].localId,
              conversationId: 'conv-1',
              serverMessageId: 2,
              role: ChatMessageRole.assistant,
              content: 'Three great pasta spots nearby.',
              createdAt: assistantTime,
            ),
          ]),
        );
      },
    );

    test(
      'should return outbox message to pending when gateway is unavailable',
      () async {
        final stack = TestChatStack.create(
          sendError: const ChatGatewayUnavailableException('relay down'),
        );
        addTearDown(stack.dispose);

        final queued = await stack.service.enqueueNewConversation(
          'Offline prompt',
        );
        await stack.service.dispatchOutboxMessage(queued);

        final afterOffline = await stack.outbox.findByClientMessageId(
          queued.clientMessageId,
        );
        expect(
          afterOffline,
          equals(
            OutboxMessage(
              clientMessageId: queued.clientMessageId,
              conversationId: queued.conversationId,
              text: 'Offline prompt',
              createdAt: queued.createdAt,
              updatedAt: stack.clock.now(),
              attemptCount: 1,
            ),
          ),
        );
      },
    );

    test('should mark outbox message failed when send is rejected', () async {
      final stack = TestChatStack.create(
        sendError: const ChatSendRejectedException('message rejected'),
      );
      addTearDown(stack.dispose);

      final queued = await stack.service.enqueueNewConversation(
        'Rejected prompt',
      );
      await stack.service.dispatchOutboxMessage(queued);

      final afterReject = await stack.outbox.findByClientMessageId(
        queued.clientMessageId,
      );
      expect(
        afterReject,
        equals(
          OutboxMessage(
            clientMessageId: queued.clientMessageId,
            conversationId: queued.conversationId,
            text: 'Rejected prompt',
            status: OutboxMessageStatus.failed,
            createdAt: queued.createdAt,
            updatedAt: stack.clock.now(),
            attemptCount: 1,
            errorMessage: 'message rejected',
          ),
        ),
      );
    });

    test('should accumulate deltas, replace on reset catch-up, reconcile on '
        'final assistant message, and ignore late deltas', () async {
      final stack = TestChatStack.create();
      addTearDown(stack.dispose);

      await stack.service.connect(_buildTarget());
      final t0 = stack.clock.now();
      final t1 = t0.add(const Duration(milliseconds: 100));
      final t2 = t0.add(const Duration(milliseconds: 200));
      final t3 = t0.add(const Duration(milliseconds: 300));
      final t4 = t0.add(const Duration(milliseconds: 400));

      final draftSnapshots = <Map<String, StreamingDraft>>[];
      final sub = stack.service.watchStreamingDrafts().listen(
        draftSnapshots.add,
      );
      addTearDown(sub.cancel);

      stack.gatewayClient
        ..emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
            timestamp: t0,
            clientMessageId: 'msg-1',
          ),
        )
        ..emitEvent(
          ChatDeltaEvent(
            conversationId: 'conv-1',
            delta: 'Hello ',
            timestamp: t1,
          ),
        )
        ..emitEvent(
          ChatDeltaEvent(
            conversationId: 'conv-1',
            delta: '🌍 café',
            timestamp: t2,
          ),
        )
        ..emitEvent(
          ChatDeltaEvent(
            conversationId: 'conv-1',
            delta: 'Hello 🌍 café — synced',
            timestamp: t3,
            reset: true,
          ),
        )
        ..emitEvent(
          ChatIncomingMessageEvent(
            IncomingChatMessage(
              conversationId: 'conv-1',
              serverMessageId: 10,
              role: ChatMessageRole.assistant,
              content: 'Hello 🌍 café — synced',
              createdAt: t4,
            ),
          ),
        )
        ..emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.finished,
            timestamp: t4,
            clientMessageId: 'msg-1',
          ),
        )
        ..emitEvent(
          ChatDeltaEvent(
            conversationId: 'conv-1',
            delta: 'late trailing chunk',
            timestamp: t4.add(const Duration(milliseconds: 50)),
          ),
        );

      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(
        draftSnapshots,
        equals([
          {
            'conv-1': StreamingDraft(
              conversationId: 'conv-1',
              text: 'Hello ',
              updatedAt: t1,
            ),
          },
          {
            'conv-1': StreamingDraft(
              conversationId: 'conv-1',
              text: 'Hello 🌍 café',
              updatedAt: t2,
            ),
          },
          {
            'conv-1': StreamingDraft(
              conversationId: 'conv-1',
              text: 'Hello 🌍 café — synced',
              updatedAt: t3,
            ),
          },
          <String, StreamingDraft>{},
        ]),
      );
      expect(stack.service.streamingDrafts, isEmpty);
      expect(stack.service.activeTurnConversations, isEmpty);
    });

    group('a full replacement of a streaming reply', () {
      const reply = 'First line.\n\nSecond line.\n\nThird line.';

      Future<String?> replaceWith(
        String replacement, {
        required String? openConversationId,
      }) async {
        final stack = TestChatStack.create();
        addTearDown(stack.dispose);
        await stack.service.connect(_buildTarget());
        final now = stack.clock.now();
        stack.gatewayClient
          ..emitEvent(
            ChatTurnEvent(
              conversationId: 'conv-1',
              status: ChatTurnStatus.started,
              timestamp: now,
            ),
          )
          ..emitEvent(
            ChatDeltaEvent(
              conversationId: 'conv-1',
              delta: reply,
              timestamp: now,
            ),
          );
        await Future<void>.delayed(const Duration(milliseconds: 10));
        stack.service.setVisibility(
          conversationId: openConversationId,
          previews: {'conv-1'},
        );
        stack.gatewayClient.emitEvent(
          ChatDeltaEvent(
            conversationId: 'conv-1',
            delta: replacement,
            timestamp: now,
            reset: true,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return stack.service.streamingDrafts['conv-1']?.text;
      }

      for (final openConversationId in [null, 'conv-2']) {
        test('should be ignored when it only has the beginning and '
            '$openConversationId is open', () async {
          expect(
            await replaceWith(
              'First line. Second li…',
              openConversationId: openConversationId,
            ),
            reply,
          );
        });
      }

      test('should be used when it has more text', () async {
        expect(
          await replaceWith(
            'First line. Second line. Third line. Fourth line.',
            openConversationId: null,
          ),
          'First line. Second line. Third line. Fourth line.',
        );
      });

      test('should be used when the text is different', () async {
        expect(
          await replaceWith('Another reply', openConversationId: null),
          'Another reply',
        );
      });

      test('should be used when the chat is open', () async {
        expect(
          await replaceWith('First', openConversationId: 'conv-1'),
          'First',
        );
      });
    });

    test('should clear active turns and streaming drafts when gateway drops '
        'mid-turn and restore cleanly on reconnect catch-up', () async {
      final stack = TestChatStack.create();
      addTearDown(stack.dispose);

      await stack.service.connect(_buildTarget());
      final t0 = stack.clock.now();
      stack.gatewayClient
        ..emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
            timestamp: t0,
          ),
        )
        ..emitEvent(
          ChatDeltaEvent(
            conversationId: 'conv-1',
            delta: 'Before drop',
            timestamp: t0,
          ),
        );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(stack.service.activeTurnConversations, equals({'conv-1'}));
      expect(
        stack.service.streamingDrafts['conv-1']?.text,
        equals('Before drop'),
      );

      stack.gatewayClient.emitConnectionState(
        ChatGatewayConnectionState.disconnected,
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(stack.service.activeTurnConversations, isEmpty);
      expect(stack.service.streamingDrafts, isEmpty);

      stack.gatewayClient
        ..emitConnectionState(ChatGatewayConnectionState.connected)
        ..emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
            timestamp: t0.add(const Duration(seconds: 1)),
          ),
        )
        ..emitEvent(
          ChatDeltaEvent(
            conversationId: 'conv-1',
            delta: 'Before drop + catch-up',
            timestamp: t0.add(const Duration(seconds: 1)),
            reset: true,
          ),
        );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(stack.service.activeTurnConversations, equals({'conv-1'}));
      expect(
        stack.service.streamingDrafts['conv-1']?.text,
        equals('Before drop + catch-up'),
      );
    });

    test('should send stopTurn, clear stale state when server reports '
        'stopped false, and reset stopping flag on error', () async {
      final stack = TestChatStack.create();
      addTearDown(stack.dispose);

      await stack.service.connect(_buildTarget());
      final t0 = stack.clock.now();
      stack.gatewayClient
        ..emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
            timestamp: t0,
          ),
        )
        ..emitEvent(
          ChatDeltaEvent(
            conversationId: 'conv-1',
            delta: 'Streaming...',
            timestamp: t0,
          ),
        );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      stack.gatewayClient.stopError = const ChatGatewayUnavailableException(
        'temporary drop',
      );
      await expectLater(
        stack.service.stopTurn('conv-1'),
        throwsA(isA<ChatGatewayUnavailableException>()),
      );
      expect(stack.service.stoppingConversations, isEmpty);
      expect(stack.service.activeTurnConversations, equals({'conv-1'}));

      stack.gatewayClient
        ..stopError = null
        ..stopResult = false;
      final stopped = await stack.service.stopTurn('conv-1');
      expect(stopped, isFalse);
      expect(stack.gatewayClient.stopRequests, equals(['conv-1', 'conv-1']));
      expect(stack.service.activeTurnConversations, isEmpty);
      expect(stack.service.streamingDrafts, isEmpty);
    });

    test('should sync conversations on connect, apply live conversation '
        'events, and support rename and delete RPCs', () async {
      final stack = TestChatStack.create();
      addTearDown(stack.dispose);

      final t0 = stack.clock.now();

      stack.gatewayClient.syncedConversations = [
        ChatConversationSummary(
          conversationId: 'conv-synced',
          title: 'Dinner on Saturday',
          titleSource: ChatConversationTitleSource.llm,
          latestMessageId: 4,
          createdAt: t0.subtract(const Duration(hours: 2)),
          updatedAt: t0.subtract(const Duration(minutes: 5)),
        ),
      ];
      final deletedEvents = <String>[];
      final sub = stack.service.watchDeletedConversations().listen(
        deletedEvents.add,
      );
      addTearDown(sub.cancel);

      await stack.service.connect(_buildTarget());

      expect(stack.gatewayClient.syncCount, equals(1));
      final synced = await stack.conversations.findById('conv-synced');
      expect(synced!.title, equals('Dinner on Saturday'));

      final receipt = await stack.service.renameConversation(
        conversationId: 'conv-synced',
        rawTitle: '  Saturday   Dinner 🍝 ',
      );
      expect(receipt.title, equals('Saturday Dinner 🍝'));
      expect(
        stack.gatewayClient.renameRequests,
        equals([
          const RecordedChatRename(
            conversationId: 'conv-synced',
            title: 'Saturday Dinner 🍝',
          ),
        ]),
      );
      expect(
        (await stack.conversations.findById('conv-synced'))!.title,
        equals('Saturday Dinner 🍝'),
      );

      stack.gatewayClient.emitEvent(
        ChatConversationEvent(
          conversationId: 'conv-synced',
          action: ChatConversationAction.updated,
          title: 'Renamed remotely',
          titleSource: ChatConversationTitleSource.user,
          updatedAt: t0,
          timestamp: t0,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(
        (await stack.conversations.findById('conv-synced'))!.title,
        equals('Renamed remotely'),
      );

      stack.gatewayClient.deleteError = const ChatConversationConflictException(
        'cannot delete while Hermes is responding',
      );
      await expectLater(
        stack.service.deleteConversation('conv-synced'),
        throwsA(isA<ChatConversationConflictException>()),
      );
      expect(await stack.conversations.findById('conv-synced'), isNotNull);

      stack.gatewayClient.deleteError = null;
      final deleted = await stack.service.deleteConversation('conv-synced');
      expect(deleted, isTrue);
      expect(await stack.conversations.findById('conv-synced'), isNull);
      expect(deletedEvents, equals(['conv-synced']));
    });

    test(
      'should background delta-sync cached conversations behind server, '
      'skip uncached and up-to-date ones, and reconcile rewound tails',
      () async {
        final stack = TestChatStack.create(historyPageSize: 2);
        addTearDown(stack.dispose);

        final t0 = stack.clock.now();
        await stack.localStore.recordHistoryBatch([
          IncomingChatMessage(
            conversationId: 'conv-behind',
            serverMessageId: 1,
            role: ChatMessageRole.user,
            content: 'Msg 1',
            createdAt: t0.subtract(const Duration(minutes: 10)),
          ),
          IncomingChatMessage(
            conversationId: 'conv-behind',
            serverMessageId: 2,
            role: ChatMessageRole.assistant,
            content: 'Msg 2',
            createdAt: t0.subtract(const Duration(minutes: 9)),
          ),
          IncomingChatMessage(
            conversationId: 'conv-same',
            serverMessageId: 5,
            role: ChatMessageRole.user,
            content: 'Up to date',
            createdAt: t0.subtract(const Duration(minutes: 8)),
          ),
          IncomingChatMessage(
            conversationId: 'conv-rewound',
            serverMessageId: 1,
            role: ChatMessageRole.user,
            content: 'Keep me',
            createdAt: t0.subtract(const Duration(minutes: 7)),
          ),
          IncomingChatMessage(
            conversationId: 'conv-rewound',
            serverMessageId: 4,
            role: ChatMessageRole.assistant,
            content: 'Undone reply',
            createdAt: t0.subtract(const Duration(minutes: 6)),
          ),
        ]);

        stack.gatewayClient
          ..syncedConversations = [
            ChatConversationSummary(
              conversationId: 'conv-uncached',
              title: 'Never opened',
              titleSource: ChatConversationTitleSource.derived,
              latestMessageId: 9,
              createdAt: t0.subtract(const Duration(hours: 1)),
              updatedAt: t0,
            ),
            ChatConversationSummary(
              conversationId: 'conv-same',
              title: 'Up to date',
              titleSource: ChatConversationTitleSource.derived,
              latestMessageId: 5,
              createdAt: t0.subtract(const Duration(hours: 1)),
              updatedAt: t0,
            ),
            ChatConversationSummary(
              conversationId: 'conv-behind',
              title: 'Behind by 3',
              titleSource: ChatConversationTitleSource.derived,
              latestMessageId: 5,
              createdAt: t0.subtract(const Duration(hours: 1)),
              updatedAt: t0,
            ),
            ChatConversationSummary(
              conversationId: 'conv-rewound',
              title: 'Rewound after /undo',
              titleSource: ChatConversationTitleSource.derived,
              latestMessageId: 1,
              createdAt: t0.subtract(const Duration(hours: 1)),
              updatedAt: t0,
            ),
          ]
          ..onFetchHistory = (request) async {
            if (request.conversationId == 'conv-behind' &&
                request.afterId == 2) {
              return ChatHistoryPage(
                conversationId: 'conv-behind',
                unchanged: false,
                hasMore: true,
                fingerprint: 'v1:delta-1',
                messages: [
                  IncomingChatMessage(
                    conversationId: 'conv-behind',
                    serverMessageId: 3,
                    role: ChatMessageRole.user,
                    content: 'Msg 3',
                    createdAt: t0.subtract(const Duration(minutes: 5)),
                  ),
                  IncomingChatMessage(
                    conversationId: 'conv-behind',
                    serverMessageId: 4,
                    role: ChatMessageRole.assistant,
                    content: 'Msg 4',
                    createdAt: t0.subtract(const Duration(minutes: 4)),
                  ),
                ],
              );
            }
            if (request.conversationId == 'conv-behind' &&
                request.afterId == 4) {
              return ChatHistoryPage(
                conversationId: 'conv-behind',
                unchanged: false,
                hasMore: false,
                fingerprint: 'v1:delta-2',
                messages: [
                  IncomingChatMessage(
                    conversationId: 'conv-behind',
                    serverMessageId: 5,
                    role: ChatMessageRole.assistant,
                    content: 'Msg 5',
                    createdAt: t0.subtract(const Duration(minutes: 3)),
                  ),
                ],
              );
            }
            if (request.conversationId == 'conv-rewound') {
              return ChatHistoryPage(
                conversationId: 'conv-rewound',
                unchanged: false,
                hasMore: false,
                fingerprint: 'v1:rewound',
                messages: [
                  IncomingChatMessage(
                    conversationId: 'conv-rewound',
                    serverMessageId: 1,
                    role: ChatMessageRole.user,
                    content: 'Keep me',
                    createdAt: t0.subtract(const Duration(minutes: 7)),
                  ),
                ],
              );
            }
            fail('Unexpected history fetch: $request');
          };

        await stack.service.connect(_buildTarget());
        await stack.service.waitForBackgroundSync();

        expect(
          stack.gatewayClient.historyRequests.map(
            (r) => (
              r.conversationId,
              r.afterId,
              r.beforeId,
              r.fingerprint != null,
            ),
          ),
          unorderedEquals([
            ('conv-behind', 2, null, false),
            ('conv-behind', 4, null, false),
            ('conv-rewound', null, null, true),
          ]),
        );

        final behindMessages = await stack.messages.listByConversation(
          'conv-behind',
        );
        expect(
          behindMessages.map((m) => m.serverMessageId),
          equals([1, 2, 3, 4, 5]),
        );

        final rewoundMessages = await stack.messages.listByConversation(
          'conv-rewound',
        );
        expect(rewoundMessages.map((m) => m.serverMessageId), equals([1]));
      },
    );

    test(
      'should verify newest page on open via fingerprint, paginate older '
      'pages, reconcile cached older edits, and reset state on disconnect',
      () async {
        final stack = TestChatStack.create(historyPageSize: 2);
        addTearDown(stack.dispose);

        final sha256 = CryptographySha256Digest();
        final t0 = stack.clock.now();
        await stack.localStore.recordHistoryBatch([
          for (var id = 1; id <= 4; id++)
            IncomingChatMessage(
              conversationId: 'conv-page',
              serverMessageId: id,
              role: id.isOdd ? ChatMessageRole.user : ChatMessageRole.assistant,
              content: id == 2 ? 'Stale cached #2' : 'Message #$id',
              createdAt: t0.add(Duration(seconds: id)),
            ),
        ]);

        final cachedNewest = await stack.messages.listPage(
          'conv-page',
          limit: 2,
        );
        final cachedNewestFp = await computeHistoryPageFingerprint(
          cachedNewest,
          sha256: sha256,
        );
        final cachedOlder = await stack.messages.listPage(
          'conv-page',
          beforeServerMessageId: 3,
          limit: 2,
        );
        final cachedOlderFp = await computeHistoryPageFingerprint(
          cachedOlder,
          sha256: sha256,
        );

        stack.gatewayClient
          ..syncedConversations = [
            ChatConversationSummary(
              conversationId: 'conv-page',
              title: 'Paginated thread',
              titleSource: ChatConversationTitleSource.derived,
              latestMessageId: 4,
              createdAt: t0,
              updatedAt: t0.add(const Duration(seconds: 4)),
            ),
          ]
          ..onFetchHistory = (request) async {
            if (request.beforeId == null) {
              expect(request.fingerprint, equals(cachedNewestFp));
              return ChatHistoryPage(
                conversationId: 'conv-page',
                unchanged: true,
                hasMore: true,
                fingerprint: cachedNewestFp,
                messages: const [],
              );
            }
            if (request.beforeId == 3) {
              expect(request.fingerprint, equals(cachedOlderFp));
              return ChatHistoryPage(
                conversationId: 'conv-page',
                unchanged: false,
                hasMore: true,
                fingerprint: 'v1:fresh-older',
                messages: [
                  IncomingChatMessage(
                    conversationId: 'conv-page',
                    serverMessageId: 1,
                    role: ChatMessageRole.user,
                    content: 'Message #1',
                    createdAt: t0.add(const Duration(seconds: 1)),
                  ),
                  IncomingChatMessage(
                    conversationId: 'conv-page',
                    serverMessageId: 2,
                    role: ChatMessageRole.assistant,
                    content: 'Fresh server #2 ✨',
                    createdAt: t0.add(const Duration(seconds: 2)),
                  ),
                ],
              );
            }
            if (request.beforeId == 1) {
              expect(request.fingerprint, isNull);
              return ChatHistoryPage(
                conversationId: 'conv-page',
                unchanged: false,
                hasMore: false,
                fingerprint: 'v1:empty',
                messages: const [],
              );
            }
            fail('Unexpected history request: $request');
          };

        await stack.service.connect(_buildTarget());
        await stack.service.reconcileConversationOnOpen('conv-page');

        expect(
          stack.service.historyStates['conv-page'],
          equals(
            const ConversationHistoryState(
              oldestVerifiedServerMessageId: 3,
              hasVerifiedNewestPage: true,
            ),
          ),
        );

        await stack.service.loadOlderHistory('conv-page');
        expect(
          (await stack.messages.listByConversation('conv-page'))[1].content,
          equals('Fresh server #2 ✨'),
        );
        expect(
          stack.service.historyStates['conv-page'],
          equals(
            const ConversationHistoryState(
              oldestVerifiedServerMessageId: 1,
              hasVerifiedNewestPage: true,
            ),
          ),
        );

        await stack.service.loadOlderHistory('conv-page');
        expect(
          stack.service.historyStates['conv-page'],
          equals(
            const ConversationHistoryState(
              oldestVerifiedServerMessageId: 1,
              hasMoreOlder: false,
              hasVerifiedNewestPage: true,
            ),
          ),
        );

        final requestCountBeforeNoOp =
            stack.gatewayClient.historyRequests.length;
        await stack.service.loadOlderHistory('conv-page');
        expect(
          stack.gatewayClient.historyRequests.length,
          equals(requestCountBeforeNoOp),
        );

        await stack.service.disconnect();
        expect(stack.service.historyStates, isEmpty);
      },
    );

    test(
      'should merge a live emoji with the first conversation summary',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        await stack.service.connect(_buildTarget());
        final time = stack.clock.now();
        final created = time.subtract(const Duration(hours: 1));
        final pending = stack.gatewayClient.pendingSync =
            Completer<ChatSyncSnapshot>();
        final syncing = stack.service.syncConversations();
        final arrived = stack.service.watchConversations().firstWhere(
          (list) => list.singleOrNull?.emoji == '🎨',
        );
        stack.gatewayClient.emitEvent(
          ChatConversationEvent(
            conversationId: 'art',
            action: ChatConversationAction.updated,
            timestamp: time,
            emoji: '🎨',
          ),
        );
        await arrived;

        pending.complete(
          ChatSyncSnapshot(
            conversations: [
              ChatConversationSummary(
                conversationId: 'art',
                title: 'Gallery',
                latestMessageId: 4,
                latestMessagePreview: 'Free on Sunday',
                createdAt: created,
                updatedAt: created,
              ),
            ],
          ),
        );
        await syncing;

        expect(
          await stack.conversations.findById('art'),
          Conversation(
            id: 'art',
            title: 'Gallery',
            emoji: '🎨',
            latestMessageId: 4,
            latestMessagePreview: 'Free on Sunday',
            createdAt: created,
            updatedAt: created,
          ),
        );
      },
    );

    test(
      'should take a synced emoji without undoing a concurrent rename',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        final time = stack.clock.now();
        stack.gatewayClient.syncedConversations = [
          ChatConversationSummary(
            conversationId: 'trip',
            title: 'Vacation',
            createdAt: time,
            updatedAt: time,
          ),
        ];
        await stack.service.connect(_buildTarget());
        final pending = stack.gatewayClient.pendingSync =
            Completer<ChatSyncSnapshot>();
        final syncing = stack.service.syncConversations();
        await stack.service.renameConversation(
          conversationId: 'trip',
          rawTitle: 'Lisbon',
        );

        pending.complete(
          ChatSyncSnapshot(
            conversations: [
              ChatConversationSummary(
                conversationId: 'trip',
                title: 'Vacation',
                emoji: '🇵🇹',
                createdAt: time,
                updatedAt: time,
              ),
            ],
          ),
        );
        await syncing;

        expect(
          await stack.conversations.findById('trip'),
          Conversation(
            id: 'trip',
            title: 'Lisbon',
            emoji: '🇵🇹',
            createdAt: time,
            updatedAt: time,
          ),
        );
      },
    );

    test(
      'should retain live updates and deletions across a stale sync snapshot',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        final time = stack.clock.now();
        final removed = ChatConversationSummary(
          conversationId: 'removed',
          createdAt: time,
          updatedAt: time,
        );
        stack.gatewayClient.syncedConversations = [
          removed,
          ChatConversationSummary(
            conversationId: 'trip',
            title: 'Lisbon',
            createdAt: time,
            updatedAt: time,
          ),
        ];
        await stack.service.connect(_buildTarget());
        final pending = stack.gatewayClient.pendingSync =
            Completer<ChatSyncSnapshot>();
        final syncing = stack.service.syncConversations();
        final arrived = stack.service.watchRecordedMessages().first;
        stack.gatewayClient
          ..emitEvent(
            ChatConversationEvent(
              conversationId: 'trip',
              action: ChatConversationAction.updated,
              emoji: '🇵🇹',
              timestamp: time.add(const Duration(seconds: 1)),
            ),
          )
          ..emitEvent(
            ChatConversationEvent(
              conversationId: 'removed',
              action: ChatConversationAction.deleted,
              timestamp: time,
            ),
          )
          ..emitEvent(
            ChatIncomingMessageEvent(
              IncomingChatMessage(
                conversationId: 'new',
                serverMessageId: 4,
                content: 'Live reply',
                role: ChatMessageRole.assistant,
                createdAt: time,
              ),
            ),
          );
        final live = await arrived;
        pending.complete(ChatSyncSnapshot(conversations: [removed]));
        await syncing;
        expect(await stack.conversations.findById('removed'), isNull);
        expect(await stack.messages.listByConversation('new'), [live]);
        expect(
          await stack.conversations.findById('trip'),
          Conversation(
            id: 'trip',
            title: 'Lisbon',
            emoji: '🇵🇹',
            createdAt: time,
            updatedAt: time,
          ),
        );
      },
    );

    test(
      'should fill history gaps without overwriting concurrent live entries',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        final time = stack.clock.now();
        IncomingChatMessage reply(int id, String text) => IncomingChatMessage(
          conversationId: 'thread',
          serverMessageId: id,
          content: text,
          role: ChatMessageRole.assistant,
          createdAt: time,
        );
        await stack.service.connect(_buildTarget());
        final started = Completer<void>();
        final pending = Completer<ChatHistoryPage>();
        stack.gatewayClient.onFetchHistory = (_) {
          started.complete();
          return pending.future;
        };
        final opening = stack.service.reconcileConversationOnOpen('thread');
        await started.future;
        final arrived = stack.service.watchRecordedMessages().firstWhere(
          (m) => m.serverMessageId == 3,
        );
        stack.gatewayClient
          ..emitEvent(ChatIncomingMessageEvent(reply(2, 'Live edit')))
          ..emitEvent(ChatIncomingMessageEvent(reply(3, 'New reply')));
        await arrived;
        pending.complete(
          ChatHistoryPage(
            conversationId: 'thread',
            unchanged: false,
            hasMore: false,
            fingerprint: 'v2:older',
            messages: [reply(1, 'Older'), reply(2, 'Stale')],
          ),
        );
        await opening;
        final stored = await stack.messages.listByConversation('thread');
        expect(stored.map((m) => m.content), [
          'Older',
          'Live edit',
          'New reply',
        ]);
      },
    );

    test(
      'should discard a pending delta when the next sync deletes its thread',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        final time = stack.clock.now();
        IncomingChatMessage reply(int id) => IncomingChatMessage(
          conversationId: 'thread',
          serverMessageId: id,
          role: ChatMessageRole.assistant,
          content: 'Reply $id',
          createdAt: time,
        );
        await stack.messages.upsert(reply(1));
        final started = Completer<void>();
        final pending = Completer<ChatHistoryPage>();
        stack.gatewayClient
          ..syncedConversations = [
            ChatConversationSummary(
              conversationId: 'thread',
              latestMessageId: 2,
              createdAt: time,
              updatedAt: time,
            ),
          ]
          ..onFetchHistory = (_) {
            started.complete();
            return pending.future;
          };
        await stack.service.connect(_buildTarget());
        await started.future;
        stack.gatewayClient.syncedConversations = [];
        await stack.service.syncConversations();
        pending.complete(
          ChatHistoryPage(
            conversationId: 'thread',
            unchanged: false,
            hasMore: false,
            fingerprint: 'v2:deleted',
            messages: [reply(2)],
          ),
        );
        await stack.service.waitForBackgroundSync();
        expect(await stack.conversations.findById('thread'), isNull);
        expect(await stack.messages.listByConversation('thread'), isEmpty);
      },
    );

    group('catching up on many changed chats', () {
      late TestChatStack stack;
      late Map<String, Completer<ChatHistoryPage>> fetches;

      setUp(() async {
        stack = TestChatStack.create();
        fetches = {};
        final now = stack.clock.now();
        final ids = [for (var i = 0; i < 6; i++) 'chat-$i'];
        await stack.localStore.recordHistoryBatch([
          for (final id in ids)
            IncomingChatMessage(
              conversationId: id,
              serverMessageId: 1,
              role: ChatMessageRole.user,
              content: 'Cached',
              createdAt: now,
            ),
        ]);
        stack.gatewayClient
          ..syncedConversations = [
            for (final id in ids)
              ChatConversationSummary(
                conversationId: id,
                title: id,
                titleSource: ChatConversationTitleSource.derived,
                latestMessageId: 2,
                createdAt: now,
                updatedAt: now,
              ),
          ]
          ..onFetchHistory = (request) =>
              (fetches[request.conversationId] = Completer()).future;
        await stack.service.connect(_buildTarget());
        await pumpEventQueue();
      });

      tearDown(() => stack.dispose());

      ChatHistoryPage reply(String id) => ChatHistoryPage(
        conversationId: id,
        unchanged: false,
        hasMore: false,
        fingerprint: 'v2:$id',
        messages: [
          IncomingChatMessage(
            conversationId: id,
            serverMessageId: 2,
            role: ChatMessageRole.assistant,
            content: 'New in $id',
            createdAt: stack.clock.now(),
          ),
        ],
      );

      test('should request several at once and store each reply', () async {
        expect(fetches, hasLength(maxConcurrentHistorySyncs));

        fetches['chat-2']!.complete(reply('chat-2'));
        await pumpEventQueue();
        expect(fetches, hasLength(maxConcurrentHistorySyncs + 1));

        while (fetches.values.any((fetch) => !fetch.isCompleted)) {
          for (final MapEntry(:key, :value) in fetches.entries) {
            if (!value.isCompleted) value.complete(reply(key));
          }
          await pumpEventQueue();
        }
        await stack.service.waitForBackgroundSync();

        for (var i = 0; i < 6; i++) {
          final messages = await stack.messages.listByConversation('chat-$i');
          expect(messages.map((message) => message.content), [
            'Cached',
            'New in chat-$i',
          ]);
        }
      });

      test('should continue past a chat that no longer exists', () async {
        fetches['chat-0']!.completeError(
          const ChatConversationNotFoundException('Deleted'),
        );
        await pumpEventQueue();

        expect(fetches, hasLength(maxConcurrentHistorySyncs + 1));
      });

      test('should start no more once Hermes is unavailable', () async {
        fetches['chat-0']!.completeError(
          const ChatGatewayUnavailableException('Busy'),
        );
        for (final id in ['chat-1', 'chat-2', 'chat-3']) {
          fetches[id]!.complete(reply(id));
        }
        await stack.service.waitForBackgroundSync();

        expect(fetches, hasLength(maxConcurrentHistorySyncs));
      });
    });

    test('should cancel in-flight background delta sync on disconnect without '
        'writing stale pages', () async {
      final stack = TestChatStack.create(historyPageSize: 2);
      addTearDown(stack.dispose);

      final t0 = stack.clock.now();
      await stack.localStore.recordHistoryBatch([
        IncomingChatMessage(
          conversationId: 'conv-cancel',
          serverMessageId: 1,
          role: ChatMessageRole.user,
          content: 'Cached 1',
          createdAt: t0,
        ),
      ]);

      final fetchStarted = Completer<void>();
      final fetchGate = Completer<ChatHistoryPage>();
      stack.gatewayClient
        ..syncedConversations = [
          ChatConversationSummary(
            conversationId: 'conv-cancel',
            title: 'Cancel test',
            titleSource: ChatConversationTitleSource.derived,
            latestMessageId: 3,
            createdAt: t0,
            updatedAt: t0,
          ),
        ]
        ..onFetchHistory = (request) {
          if (!fetchStarted.isCompleted) {
            fetchStarted.complete();
          }
          return fetchGate.future;
        };

      await stack.service.connect(_buildTarget());
      await fetchStarted.future;
      await stack.service.disconnect();

      fetchGate.complete(
        ChatHistoryPage(
          conversationId: 'conv-cancel',
          unchanged: false,
          hasMore: false,
          fingerprint: 'v1:cancelled',
          messages: [
            IncomingChatMessage(
              conversationId: 'conv-cancel',
              serverMessageId: 2,
              role: ChatMessageRole.assistant,
              content: 'Should be discarded after disconnect',
              createdAt: t0.add(const Duration(seconds: 5)),
            ),
          ],
        ),
      );
      await stack.service.waitForBackgroundSync();

      final remaining = await stack.messages.listByConversation('conv-cancel');
      expect(remaining.map((m) => m.serverMessageId), equals([1]));
    });

    test(
      'should distinguish relay vs Hermes unreachability, back off reconnects '
      'exponentially, and preserve disconnectedSince across retries',
      () async {
        final stack = TestChatStack.create(
          initialTime: DateTime.utc(2026, 12, 10, 19, 21),
          connectError: const ChatGatewayUnavailableException(
            'TCP connection refused',
            reason: ChatUnreachableReason.relay,
          ),
          reconnectPolicy: const ChatReconnectPolicy(
            maxDelay: Duration(seconds: 4),
          ),
        );
        addTearDown(stack.dispose);

        await stack.service.connect(_buildTarget());

        final firstDisconnectedAt = DateTime.utc(2026, 12, 10, 19, 21);
        expect(
          stack.service.connectionSnapshot,
          equals(
            ChatConnectionSnapshot(
              state: ChatGatewayConnectionState.disconnected,
              unreachableReason: ChatUnreachableReason.relay,
              disconnectedSince: firstDisconnectedAt,
              detail: 'TCP connection refused',
            ),
          ),
        );
        expect(
          stack.delayScheduler.pending.map((entry) => entry.delay).toList(),
          equals([const Duration(seconds: 1)]),
        );

        stack.clock.advance(const Duration(minutes: 2));
        stack.gatewayClient.connectError =
            const ChatGatewayUnavailableException('plugin offline (4404)');
        expect(stack.delayScheduler.fireNext(), isTrue);
        await Future<void>.delayed(Duration.zero);

        expect(
          stack.service.connectionSnapshot,
          equals(
            ChatConnectionSnapshot(
              state: ChatGatewayConnectionState.disconnected,
              unreachableReason: ChatUnreachableReason.hermes,
              disconnectedSince: firstDisconnectedAt,
              detail: 'plugin offline (4404)',
            ),
          ),
        );
        expect(
          stack.delayScheduler.pending.map((entry) => entry.delay).toList(),
          equals([const Duration(seconds: 2)]),
        );

        expect(stack.delayScheduler.fireNext(), isTrue);
        await Future<void>.delayed(Duration.zero);
        expect(
          stack.delayScheduler.pending.map((entry) => entry.delay).toList(),
          equals([const Duration(seconds: 4)]),
        );

        expect(stack.delayScheduler.fireNext(), isTrue);
        await Future<void>.delayed(Duration.zero);
        expect(
          stack.delayScheduler.pending.map((entry) => entry.delay).toList(),
          equals([const Duration(seconds: 4)]),
        );

        stack.gatewayClient.connectError = null;
        expect(stack.delayScheduler.fireNext(), isTrue);
        await Future<void>.delayed(Duration.zero);

        expect(
          stack.service.connectionSnapshot,
          equals(const ChatConnectionSnapshot.connected()),
        );
        expect(stack.delayScheduler.pending, isEmpty);
      },
    );

    test(
      'should flush queued outbox messages in FIFO order on reconnect, handle '
      'deduplicated receipts, and stop immediately if connection drops '
      'mid-flush',
      () async {
        final stack = TestChatStack.create(
          initialTime: DateTime.utc(2026, 12, 10, 19, 21),
          connectError: const ChatGatewayUnavailableException('plugin offline'),
        );
        addTearDown(stack.dispose);

        await stack.service.connect(_buildTarget());

        final first = await stack.service.enqueueNewConversation(
          'First offline message 🧳',
        );
        stack.clock.advance(const Duration(seconds: 10));
        final second = await stack.service.enqueueMessage(
          conversationId: first.conversationId,
          rawText: 'Second offline message',
        );
        stack.clock.advance(const Duration(seconds: 10));
        final third = await stack.service.enqueueMessage(
          conversationId: first.conversationId,
          rawText: 'Third offline message',
        );

        await stack.service.flushOutbox();
        expect(stack.gatewayClient.sentMessages, isEmpty);

        var sendAttempt = 0;
        stack.gatewayClient
          ..connectError = null
          ..onSendMessage = (request) async {
            sendAttempt += 1;
            if (sendAttempt == 1) {
              return ChatSendReceipt(
                conversationId: request.conversationId,
                clientMessageId: request.clientMessageId,
                deduplicated: true,
              );
            }
            if (sendAttempt == 2) {
              stack.gatewayClient.emitConnectionState(
                ChatGatewayConnectionState.disconnected,
              );
              throw const ChatGatewayUnavailableException(
                'relay dropped mid-flush',
                reason: ChatUnreachableReason.relay,
              );
            }
            return ChatSendReceipt(
              conversationId: request.conversationId,
              clientMessageId: request.clientMessageId,
              deduplicated: false,
            );
          };

        expect(stack.delayScheduler.fireNext(), isTrue);
        await Future<void>.delayed(Duration.zero);
        await stack.service.waitForOutboxFlush();

        expect(
          stack.gatewayClient.sentMessages,
          equals([
            RecordedChatSend(
              conversationId: first.conversationId,
              clientMessageId: first.clientMessageId,
              text: 'First offline message 🧳',
            ),
            RecordedChatSend(
              conversationId: second.conversationId,
              clientMessageId: second.clientMessageId,
              text: 'Second offline message',
            ),
          ]),
        );

        final persistedFirst = await stack.messages.listByConversation(
          first.conversationId,
        );
        expect(
          persistedFirst.map((m) => (m.clientMessageId, m.content)).toList(),
          equals([(first.clientMessageId, 'First offline message 🧳')]),
        );
        expect(
          await stack.outbox.findByClientMessageId(first.clientMessageId),
          isNull,
        );
        expect(
          (await stack.outbox.findByClientMessageId(second.clientMessageId))
              ?.status,
          equals(OutboxMessageStatus.pending),
        );
        expect(
          (await stack.outbox.findByClientMessageId(third.clientMessageId))
              ?.status,
          equals(OutboxMessageStatus.pending),
        );

        expect(stack.delayScheduler.fireNext(), isTrue);
        await Future<void>.delayed(Duration.zero);
        await stack.service.waitForOutboxFlush();

        expect(
          stack.gatewayClient.sentMessages.skip(2).toList(),
          equals([
            RecordedChatSend(
              conversationId: second.conversationId,
              clientMessageId: second.clientMessageId,
              text: 'Second offline message',
            ),
            RecordedChatSend(
              conversationId: third.conversationId,
              clientMessageId: third.clientMessageId,
              text: 'Third offline message',
            ),
          ]),
        );
      },
    );

    test('should not auto-flush rejected outbox messages on reconnect until '
        'explicitly retried with retryOutboxMessage', () async {
      final stack = TestChatStack.create();
      addTearDown(stack.dispose);

      await stack.service.connect(_buildTarget());
      stack.gatewayClient.sendError = const ChatSendRejectedException(
        'invalid params',
      );

      final queued = await stack.service.enqueueNewConversation(
        'Add a checked bag for the way back.',
      );
      await stack.service.flushOutbox();

      final failedRow = await stack.outbox.findByClientMessageId(
        queued.clientMessageId,
      );
      expect(failedRow?.status, equals(OutboxMessageStatus.failed));

      stack.gatewayClient
        ..sendError = null
        ..emitConnectionState(ChatGatewayConnectionState.disconnected);
      await Future<void>.delayed(Duration.zero);
      expect(stack.delayScheduler.fireNext(), isTrue);
      await Future<void>.delayed(Duration.zero);

      expect(stack.gatewayClient.sentMessages, hasLength(1));

      await stack.service.retryOutboxMessage(queued.clientMessageId);
      await stack.service.waitForOutboxFlush();

      expect(
        stack.gatewayClient.sentMessages,
        equals([
          RecordedChatSend(
            conversationId: queued.conversationId,
            clientMessageId: queued.clientMessageId,
            text: 'Add a checked bag for the way back.',
          ),
          RecordedChatSend(
            conversationId: queued.conversationId,
            clientMessageId: queued.clientMessageId,
            text: 'Add a checked bag for the way back.',
          ),
        ]),
      );
      expect(
        (await stack.outbox.findByClientMessageId(queued.clientMessageId))
            ?.status,
        equals(OutboxMessageStatus.sending),
      );
    });

    test('should track failed turn state across transient disconnects and send '
        '/retry when retryFailedTurn is called', () async {
      final stack = TestChatStack.create();
      addTearDown(stack.dispose);

      await stack.service.connect(_buildTarget());
      final failedAt = stack.clock.now().add(const Duration(seconds: 3));

      stack.gatewayClient
        ..emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-fail',
            status: ChatTurnStatus.started,
            timestamp: stack.clock.now(),
            clientMessageId: 'msg-1',
          ),
        )
        ..emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-fail',
            status: ChatTurnStatus.failed,
            timestamp: failedAt,
            clientMessageId: 'msg-1',
            error: 'HTTP 500: upstream failure',
          ),
        );
      await Future<void>.delayed(Duration.zero);

      expect(
        stack.service.failedTurns,
        equals({
          'conv-fail': FailedTurnState(
            conversationId: 'conv-fail',
            failedAt: failedAt,
            clientMessageId: 'msg-1',
            error: 'HTTP 500: upstream failure',
          ),
        }),
      );

      stack.gatewayClient.emitConnectionState(
        ChatGatewayConnectionState.disconnected,
      );
      await Future<void>.delayed(Duration.zero);
      expect(stack.service.failedTurns.containsKey('conv-fail'), isTrue);

      expect(stack.delayScheduler.fireNext(), isTrue);
      await Future<void>.delayed(Duration.zero);

      final retryQueued = await stack.service.retryFailedTurn('conv-fail');
      await stack.service.waitForOutboxFlush();

      expect(stack.service.failedTurns, isEmpty);
      expect(
        stack.gatewayClient.sentMessages,
        equals([
          RecordedChatSend(
            conversationId: 'conv-fail',
            clientMessageId: retryQueued.clientMessageId,
            text: retryTurnCommandText,
          ),
        ]),
      );
    });

    test('should suspend the connection after the background grace period and '
        'reconnect on foreground resume', () async {
      final stack = await TestChatStack.open();
      addTearDown(stack.dispose);

      await stack.service.connect(_buildTarget());
      expect(stack.gatewayClient.connectedTargets, hasLength(1));
      expect(stack.gatewayClient.disconnectCount, 0);

      stack.service.setForeground(active: false, suspendConnection: true);
      expect(stack.gatewayClient.disconnectCount, 0);
      expect(stack.delayScheduler.pending, hasLength(1));
      expect(
        stack.delayScheduler.pending.single.delay,
        const Duration(seconds: 30),
      );

      expect(stack.delayScheduler.fireNext(), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(stack.gatewayClient.disconnectCount, 1);
      expect(stack.delayScheduler.pending, isEmpty);

      stack.service.setForeground(active: true);
      await Future<void>.delayed(Duration.zero);
      expect(stack.gatewayClient.connectedTargets, hasLength(2));
      expect(stack.service.connectionSnapshot.isConnected, isTrue);
    });

    test(
      'should cancel pending background suspension when resumed early',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);

        await stack.service.connect(_buildTarget());
        stack.service.setForeground(active: false, suspendConnection: true);
        expect(stack.delayScheduler.pending, hasLength(1));

        stack.service.setForeground(active: true);
        await Future<void>.delayed(Duration.zero);
        expect(stack.delayScheduler.pending, isEmpty);
        expect(stack.gatewayClient.disconnectCount, 0);
        expect(stack.gatewayClient.connectedTargets, hasLength(1));
      },
    );

    test(
      'should wait for an in-flight background disconnect before reconnecting',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);

        await stack.service.connect(_buildTarget());
        final disconnectGate = Completer<void>();
        stack.gatewayClient.disconnectGate = disconnectGate;

        stack.service.setForeground(active: false, suspendConnection: true);
        expect(stack.delayScheduler.fireNext(), isTrue);
        await Future<void>.delayed(Duration.zero);
        expect(stack.gatewayClient.disconnectCount, 1);

        stack.service.setForeground(active: true);
        await Future<void>.delayed(Duration.zero);
        expect(stack.gatewayClient.connectedTargets, hasLength(1));

        disconnectGate.complete();
        stack.gatewayClient.disconnectGate = null;
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(stack.gatewayClient.connectedTargets, hasLength(2));
        expect(stack.service.connectionSnapshot.isConnected, isTrue);
      },
    );
  });

  group('ChatController', () {
    test(
      'should scope pane and list notifications to affected conversations',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);

        await stack.service.connect(_buildTarget());
        stack.controller.openConversation('conv-active');
        await Future<void>.delayed(const Duration(milliseconds: 20));

        var paneNotifications = 0;
        var listNotifications = 0;
        void onPane() => paneNotifications += 1;
        void onList() => listNotifications += 1;
        stack.controller.activePaneChanges.addListener(onPane);
        stack.controller.conversationListChanges.addListener(onList);
        addTearDown(() {
          stack.controller.activePaneChanges.removeListener(onPane);
          stack.controller.conversationListChanges.removeListener(onList);
        });

        stack.gatewayClient
          ..emitEvent(
            ChatTurnEvent(
              conversationId: 'conv-other',
              status: ChatTurnStatus.started,
              timestamp: stack.clock.now(),
            ),
          )
          ..emitEvent(
            ChatStepEvent(
              conversationId: 'conv-other',
              step: ActivityStep(
                stepId: 'step-other',
                kind: ActivityStepKind.tool,
                status: ActivityStepStatus.running,
                timestamp: stack.clock.now(),
                toolName: 'web_search',
              ),
            ),
          );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(paneNotifications, equals(0));
        expect(listNotifications, greaterThan(0));

        listNotifications = 0;
        await stack.controller.submitMessage('');
        expect(paneNotifications, greaterThan(0));
        expect(listNotifications, equals(0));
      },
    );

    test('should show a loaded conversation with its saved and queued messages '
        'at once', () async {
      final stack = await TestChatStack.open();
      addTearDown(stack.dispose);
      final saved = await stack.messages.upsert(
        IncomingChatMessage(
          conversationId: 'trip',
          serverMessageId: 4,
          role: ChatMessageRole.assistant,
          content: 'The Shinkansen leaves at 9:12 🚄',
          createdAt: DateTime.utc(2026, 3, 1, 9),
        ),
      );
      final queued = OutboxMessage(
        clientMessageId: 'queued-1',
        conversationId: 'trip',
        text: 'Book two seats',
        createdAt: DateTime.utc(2026, 3, 1, 10),
        updatedAt: DateTime.utc(2026, 3, 1, 10),
      );
      await stack.outbox.enqueue(queued);

      final loaded = await stack.controller.loadConversation('trip');
      stack.controller.openLoadedConversation(loaded);

      expect(stack.controller.activeTimeline, [
        PersistedMessageEntry(saved),
        OutboxMessageEntry(queued),
      ]);
    });

    test('should show the newest page of a long loaded conversation at once '
        'and offer its older messages', () async {
      final stack = await TestChatStack.open(historyPageSize: 2);
      addTearDown(stack.dispose);
      final saved = [
        for (var id = 1; id <= 5; id++)
          await stack.messages.upsert(
            IncomingChatMessage(
              conversationId: 'trip',
              serverMessageId: id,
              role: ChatMessageRole.assistant,
              content: 'Stop $id on the way to Kyoto',
              createdAt: DateTime.utc(2026, 3, 1, 9, id),
            ),
          ),
      ];

      final loaded = await stack.controller.loadConversation('trip');
      stack.controller.openLoadedConversation(loaded);

      expect(stack.controller.activeTimeline, [
        PersistedMessageEntry(saved[3]),
        PersistedMessageEntry(saved[4]),
      ]);
      expect(stack.controller.canLoadOlderHistory, isTrue);
    });
  });
}
