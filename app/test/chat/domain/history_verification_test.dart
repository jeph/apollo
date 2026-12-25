import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/chat/data/drift_message_repository.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_history_fingerprint.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/shared/crypto/cryptography_sha256_digest.dart';
import 'package:apollo/storage/data/apollo_database.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/chat_fakes.dart';

final _time = DateTime.utc(2026, 12, 10, 19, 26);

final _target = ChatGatewayTarget(
  relayUri: Uri.parse('wss://relay.example.test'),
  mailboxId: 'mailbox-1',
  deviceId: 'device-1',
  deviceSecret: Uint8List(32),
  pluginPublicKey: Uint8List(32),
);

ActivityStep _search(String result) => ActivityStep(
  stepId: 'search',
  kind: ActivityStepKind.tool,
  status: ActivityStepStatus.completed,
  timestamp: _time,
  toolName: 'web_search',
  arguments: '{"query":"ristorante 🍝"}',
  result: result,
);

void main() {
  group('Checking the newest page of a chat', () {
    late TestChatStack stack;
    late Map<String, Map<int, IncomingChatMessage>> onHermes;
    Future<void> Function()? beforeDescribingPage;

    IncomingChatMessage message(
      String chat,
      int id, {
      String? content,
      String? clientId,
      List<ActivityStep> steps = const [],
      ChatMessageRole role = ChatMessageRole.assistant,
    }) => IncomingChatMessage(
      conversationId: chat,
      serverMessageId: id,
      clientMessageId: clientId,
      role: role,
      content: content ?? 'Reply $id',
      createdAt: _time.add(Duration(seconds: id)),
      steps: steps,
    );

    Future<T> describeWhenReady<T>(
      ApolloDatabase db,
      DatabaseTask<T> task,
    ) async {
      final prepare = beforeDescribingPage;
      beforeDescribingPage = null;
      await prepare?.call();
      return await task(db);
    }

    void change(IncomingChatMessage next) =>
        (onHermes[next.conversationId] ??= {})[next.serverMessageId!] = next;

    Future<void> failToSave(IncomingChatMessage next) async {
      await stack.db.customStatement(
        'CREATE TRIGGER full BEFORE INSERT ON messages '
        "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
      );
      change(next);
      stack.gatewayClient.emitEvent(ChatIncomingMessageEvent(next));
      await pumpEventQueue();
      await stack.db.customStatement('DROP TRIGGER full');
    }

    Future<void> announce(IncomingChatMessage next) async {
      change(next);
      stack.gatewayClient.emitEvent(ChatIncomingMessageEvent(next));
      await pumpEventQueue();
    }

    Future<String> fingerprintOf(List<IncomingChatMessage> page) =>
        computeHistoryPageFingerprint([
          for (final item in page) item.toMessage(),
        ], sha256: CryptographySha256Digest());

    Future<ChatHistoryPage> serve(RecordedHistoryFetch request) async {
      final before = request.beforeId;
      final after = request.afterId;
      final all = [
        for (final MapEntry(:key, :value)
            in onHermes[request.conversationId]!.entries)
          if ((before == null || key < before) &&
              (after == null || key > after))
            value,
      ]..sort((a, b) => a.serverMessageId!.compareTo(b.serverMessageId!));
      final skipped = (all.length - request.limit!).clamp(0, all.length);
      final page = after == null
          ? all.sublist(skipped)
          : all.sublist(0, all.length - skipped);
      final fingerprint = await fingerprintOf(page);
      final unchanged = fingerprint == request.fingerprint;
      return ChatHistoryPage(
        conversationId: request.conversationId,
        unchanged: unchanged,
        messages: unchanged ? const [] : page,
        hasMore: skipped > 0,
        fingerprint: fingerprint,
      );
    }

    Future<void> open(String chat) async {
      stack.controller.openConversation(chat);
      await pumpEventQueue();
    }

    List<String> checkedChats() => [
      for (final request in stack.gatewayClient.historyRequests)
        request.conversationId,
    ];

    Future<List<String>> saved(String chat) async => [
      for (final item in await stack.messages.listByConversation(chat))
        item.content,
    ];

    Future<void> start() async {
      onHermes = {};
      stack = await TestChatStack.open(
        historyPageSize: 3,
        runInBackground: describeWhenReady,
      );
      stack.gatewayClient
        ..onFetchHistory = serve
        ..syncedConversations = [
          for (final chat in ['dinner', 'trains'])
            ChatConversationSummary(
              conversationId: chat,
              title: chat,
              latestMessageId: 3,
              createdAt: _time,
              updatedAt: _time,
            ),
        ];
      for (final chat in ['dinner', 'trains']) {
        for (var id = 1; id <= 3; id++) {
          change(message(chat, id));
        }
        await stack.messages.upsertAll(onHermes[chat]!.values.toList());
      }
      await stack.service.connect(_target);
    }

    Future<void> addSecondPage() async {
      for (var id = 4; id <= 6; id++) {
        change(message('dinner', id));
      }
      await stack.messages.upsertAll(onHermes['dinner']!.values.toList());
    }

    setUp(start);
    tearDown(() => stack.dispose());

    test('should ask Hermes once per chat when going back and forth', () async {
      await open('dinner');
      await open('trains');
      await open('dinner');
      await open('trains');

      expect(checkedChats(), ['dinner', 'trains']);
    });

    test('should ask once when chats are switched faster than Hermes '
        'answers', () async {
      final answer = Completer<void>();
      stack.gatewayClient.onFetchHistory = (request) async {
        await answer.future;
        return await serve(request);
      };
      await open('dinner');
      await open('trains');
      await open('dinner');

      answer.complete();
      await pumpEventQueue();

      expect(checkedChats(), ['dinner', 'trains']);
    });

    test('should check an open chat again after a reconnect and show what '
        'changed meanwhile', () async {
      await open('dinner');
      await open('trains');
      stack.gatewayClient.historyRequests.clear();
      stack.gatewayClient.emitConnectionState(
        ChatGatewayConnectionState.disconnected,
      );
      await pumpEventQueue();
      change(message('trains', 2, content: 'Track 9 🚄'));
      change(message('dinner', 3, steps: [_search('Tre')]));

      await stack.service.connect(_target);
      await pumpEventQueue();

      expect(checkedChats().where((chat) => chat == 'trains'), hasLength(1));
      expect(
        [
          for (final item in stack.controller.activeTimeline)
            (item as PersistedMessageEntry).message.content,
        ],
        ['Reply 1', 'Track 9 🚄', 'Reply 3'],
      );

      await open('dinner');
      final corrected = await stack.messages.listByConversation('dinner');
      expect(await stack.messages.listSteps(corrected.last.localId!), [
        _search('Tre'),
      ]);
    });

    test('should keep a hidden chat equal to Hermes without asking, through '
        'new, edited, steered and merged messages', () async {
      await open('dinner');
      await open('trains');
      stack.gatewayClient.historyRequests.clear();

      await announce(message('dinner', 4, steps: [_search('Uno')]));
      await announce(message('dinner', 4, steps: [_search('Due ✨')]));
      await announce(message('dinner', 3, content: 'Edited'));
      for (final (id, text) in [
        ('steer-1', 'Outside 🌙\nor by the window'),
        ('steer-2', 'For four'),
      ]) {
        await stack.messages.upsert(
          IncomingChatMessage(
            conversationId: 'dinner',
            clientMessageId: id,
            role: ChatMessageRole.user,
            content: text,
            createdAt: _time.add(const Duration(seconds: 5)),
          ),
        );
      }
      await announce(
        IncomingChatMessage(
          conversationId: 'dinner',
          serverMessageId: 5,
          clientMessageId: 'steer-1',
          mergedClientMessageIds: const ['steer-2'],
          role: ChatMessageRole.user,
          content: 'Outside 🌙\nor by the window\nFor four',
          steeringParts: const ['Outside 🌙\nor by the window', 'For four'],
          createdAt: _time.add(const Duration(seconds: 5)),
          steps: [_search('Tre')],
        ),
      );
      await open('dinner');

      expect(checkedChats(), isEmpty);
      expect(await saved('dinner'), [
        'Reply 1',
        'Reply 2',
        'Edited',
        'Reply 4',
        'Outside 🌙\nor by the window\nFor four',
      ]);
      final kept = await stack.messages.describePage('dinner', limit: 3);
      expect(
        kept?.fingerprint,
        await fingerprintOf([
          for (final id in [3, 4, 5]) onHermes['dinner']![id]!,
        ]),
      );
    });

    test('should still check the newest page after only loading older '
        'messages', () async {
      await addSecondPage();

      await stack.service.loadOlderHistory('dinner');
      await stack.service.reconcileConversationOnOpen('dinner');
      await stack.service.reconcileConversationOnOpen('dinner');

      expect(
        [
          for (final request in stack.gatewayClient.historyRequests)
            request.beforeId,
        ],
        [4, null],
      );
    });

    test('should check again after resending a message Hermes already '
        'had', () async {
      await open('dinner');
      stack.gatewayClient.onSendMessage = (request) async {
        await announce(
          message(
            'dinner',
            4,
            content: 'Book it',
            clientId: request.clientMessageId,
            role: ChatMessageRole.user,
          ),
        );
        return ChatSendReceipt(
          conversationId: request.conversationId,
          clientMessageId: request.clientMessageId,
          deduplicated: true,
        );
      };
      await stack.service.enqueueMessage(
        conversationId: 'dinner',
        rawText: '/queue Book it',
      );
      await stack.service.flushOutbox();
      await pumpEventQueue();

      await open('trains');
      await open('dinner');

      expect((await saved('dinner')).last, 'Book it');
    });

    test('should check again when a change could not be saved', () async {
      await stack.dispose();
      final errors = <Object>[];
      await runZonedGuarded(() async {
        await start();
        await open('dinner');
        await failToSave(message('dinner', 4, content: 'Booked'));

        await open('trains');
        await open('dinner');
      }, (error, _) => errors.add(error));

      expect(errors.single.toString(), contains('disk full'));
      expect((await saved('dinner')).last, 'Booked');
    });

    test('should check again when a change could not be saved while loading '
        'older messages failed', () async {
      await stack.dispose();
      final errors = <Object>[];
      await runZonedGuarded(() async {
        await start();
        await addSecondPage();
        await open('dinner');
        beforeDescribingPage = () =>
            failToSave(message('dinner', 7, content: 'Booked'));
        stack.gatewayClient.onFetchHistory = (_) =>
            throw const ChatGatewayUnavailableException('busy');
        await stack.service.loadOlderHistory('dinner');
        stack.gatewayClient
          ..onFetchHistory = serve
          ..historyRequests.clear();

        await open('trains');
        await open('dinner');
      }, (error, _) => errors.add(error));

      expect(errors.single.toString(), contains('disk full'));
      expect(checkedChats(), ['trains', 'dinner']);
      expect((await saved('dinner')).last, 'Booked');
    });

    test('should not ask for older messages of a chat deleted while its saved '
        'ones are read', () async {
      await addSecondPage();
      await open('dinner');
      stack.gatewayClient.historyRequests.clear();
      beforeDescribingPage = () => stack.service.deleteConversation('dinner');

      await stack.service.loadOlderHistory('dinner');

      expect(checkedChats(), isEmpty);
      expect(stack.service.historyStates, isNot(contains('dinner')));
    });

    test('should check again after saving a window loaded before a '
        'reconnect', () async {
      const newest = 10 + messageWindowSide + 2;
      for (var id = 4; id <= newest; id++) {
        change(message('dinner', id));
      }
      final window = await stack.service.openWindowAround('dinner', 10);
      expect(window!.messages.last.serverMessageId, newest - 2);
      stack.gatewayClient.emitConnectionState(
        ChatGatewayConnectionState.disconnected,
      );
      await pumpEventQueue();
      change(message('dinner', newest - 2, content: 'Edited while away'));
      await stack.service.connect(_target);
      await stack.service.reconcileConversationOnOpen('dinner');
      expect(await saved('dinner'), contains('Edited while away'));

      final complete = await stack.service.extendNewer('dinner', window);
      expect(complete.hasNewer, isFalse);
      expect(await saved('dinner'), isNot(contains('Edited while away')));
      await stack.service.reconcileConversationOnOpen('dinner');

      expect(await saved('dinner'), contains('Edited while away'));
    });
  });
}
