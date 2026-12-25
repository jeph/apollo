import 'dart:async';

import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/rpc/data/json_rpc_client_adapter.dart';
import 'package:apollo/rpc/data/rpc_message_codec.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:json_rpc_2/json_rpc_2.dart' as json_rpc_2;
import 'package:stream_channel/stream_channel.dart';

import '../support/chat_fakes.dart';
import '../support/noise_rpc_server.dart';
import '../support/recording_log_sink.dart';

const SyncPosition _position = (
  conversationCursor: 'epoch:1',
  inboxRevision: 4,
);

Map<String, Object?> _prompt(String id) => {
  'prompt_id': id,
  'conversation_id': 'trip',
  'kind': 'approval',
  'timestamp_ms': 1700000000000,
  'approval': {
    'command': 'ls',
    'reason': 'List files',
    'actions': <Object?>[],
    'smart_denied': false,
    'timeout_seconds': 300,
  },
};

Map<String, Object?> _page(
  String cursor, {
  List<Object?> prompts = const [],
  Map<String, Object?> more = const {},
}) => {
  ...emptySyncMetadata,
  'conversation_cursor': cursor,
  'inbox_revision': 5,
  'conversations': <Object?>[],
  'prompts': prompts,
  'inbox': <Object?>[],
  ...more,
};

Map<String, Object?> _conversation(String title, int updatedAtMs) => {
  'conversation_id': 'trip',
  'title': title,
  'title_source': 'llm',
  'latest_message_id': null,
  'created_at_ms': 1700000000000,
  'updated_at_ms': updatedAtMs,
};

void main() {
  group('The hello of a reconnecting phone', () {
    test('should carry nothing but how far the phone has synced', () {
      final hello = decodeRpcMessage(
        encodeHello(
          protocolVersion: apolloProtocolVersion,
          syncFrom: _position,
        ),
      );

      expect((hello! as Map)['params'], {
        'protocol_version': apolloProtocolVersion,
        'sync_from': {'conversation_cursor': 'epoch:1', 'inbox_revision': 4},
      });
    });

    test('should fit into the first message of the handshake', () {
      const relayLimit = 1024;
      const noiseOverhead = 32 + 16;

      final hello = encodeHello(
        protocolVersion: apolloProtocolVersion,
        syncFrom: (
          conversationCursor: 'x' * 128,
          inboxRevision: 9223372036854775807,
        ),
      );

      expect(hello.length + noiseOverhead, lessThan(relayLimit));
    });
  });

  group('The answer to a sync asked for in the hello', () {
    late json_rpc_2.Peer hermes;
    late JsonRpcClientAdapter client;
    late List<Map<Object?, Object?>> requests;
    late List<RpcServerEvent> events;

    setUp(() {
      final channel = StreamChannelController<Object?>();
      requests = [];
      events = [];
      hermes = json_rpc_2.Peer.withoutJson(channel.foreign)
        ..registerMethod('sync', (json_rpc_2.Parameters params) {
          requests.add(params.asMap);
          return _page('asked');
        });
      unawaited(hermes.listen());
      client = JsonRpcClientAdapter(
        channel.local,
        checkConnectionEvery: (_) {},
        checkConnectionNow: (_) {},
        remoteEnd: () => null,
        log: quietLogger,
        helloSyncFrom: _position,
      )..events.listen(events.add);
      addTearDown(client.close);
    });

    void answer(Object? result) =>
        hermes.sendNotification('synced', {'result': result});

    Future<SyncSnapshot> sync({
      List<String> knownPromptIds = const [],
      SyncPosition from = _position,
    }) => client.sync(
      conversationCursor: from.conversationCursor,
      inboxRevision: from.inboxRevision,
      knownPromptIds: knownPromptIds,
    );

    test('should replace the first request, and only that one', () async {
      answer(_page('early'));

      expect((await sync()).conversationCursor, 'early');
      expect(requests, isEmpty);
      expect((await sync()).conversationCursor, 'asked');
    });

    test('should be awaited when it is still on its way', () async {
      final synced = sync();
      await pumpEventQueue();
      answer(_page('early'));

      expect((await synced).conversationCursor, 'early');
      expect(requests, isEmpty);
    });

    test('should close the prompts it no longer lists', () async {
      answer(_page('early', prompts: [_prompt('open'), _prompt('new')]));

      final synced = await sync(knownPromptIds: ['open', 'closed']);

      expect(synced.closedPromptIds, ['closed']);
      expect(synced.prompts.map((prompt) => prompt.promptId), ['open', 'new']);
    });

    test('should continue with ordinary requests when it is long', () async {
      answer(_page('early', more: {'continuation': 3}));

      final first = await sync();
      await client.sync(
        conversationCursor: 'epoch:1',
        inboxRevision: first.inboxRevision,
        continuation: first.continuation,
      );

      expect(first.continuation, 3);
      expect(requests.single['continuation'], 3);
    });

    for (final (reason, result, from, known) in [
      ('Hermes could not sync', null, _position, <String>[]),
      ('it is unreadable', {'conversation_cursor': 7}, _position, <String>[]),
      (
        'the phone has synced further since',
        _page('early'),
        (conversationCursor: 'epoch:2', inboxRevision: 4),
        <String>[],
      ),
      (
        'it cannot show yet which prompts have closed',
        _page('early', more: {'continuation': 3}),
        _position,
        ['open'],
      ),
    ]) {
      test('should be replaced by a request when $reason', () async {
        answer(result);

        final synced = await sync(from: from, knownPromptIds: known);

        expect(synced.conversationCursor, 'asked');
        expect(requests.single['known_prompt_ids'], known);
      });
    }

    test('should hold back newer events until it is used', () async {
      void delta(String text) => hermes.sendNotification('delta', {
        'conversation_id': 'trip',
        'delta': text,
        'timestamp_ms': 1700000000000,
        'reset': false,
      });
      List<String> received() => [
        for (final event in events) (event as DeltaServerEvent).delta,
      ];

      delta('older');
      answer(_page('early'));
      delta('newer');
      delta('newest');
      await pumpEventQueue();
      expect(received(), ['older']);

      await sync();
      delta('last');
      await pumpEventQueue();
      expect(received(), ['older', 'newer', 'newest', 'last']);
    });

    test('should not be waited for after the connection drops', () async {
      final synced = expectLater(sync(), throwsA(isA<RpcTransportException>()));
      await pumpEventQueue();
      await hermes.close();

      await synced.timeout(const Duration(seconds: 5));
    });

    test('should be lost with the connection it came over', () async {
      answer(_page('early'));
      await pumpEventQueue();
      await hermes.close();
      await pumpEventQueue();

      expect((await sync()).conversationCursor, 'early');
      await expectLater(sync(), throwsA(isA<RpcTransportException>()));
    });
  });

  group('Chats after reconnecting', () {
    test('should keep a change that came right after the answer', () async {
      var syncRequests = 0;
      final gateway = await connectChat(
        (peer) => peer.registerMethod('sync', (json_rpc_2.Parameters _) {
          syncRequests++;
          return _page('asked');
        }),
        answerHelloSync: (peer) => peer
          ..sendNotification('synced', {
            'result': _page(
              'early',
              more: {
                'conversations': [_conversation('Before', 1700000001000)],
              },
            ),
          })
          ..sendNotification('conversation', {
            ..._conversation('After', 1700000002000),
            'action': 'updated',
            'timestamp_ms': 1700000002000,
          }),
      );
      final stack = await TestChatStack.open(gateway: gateway.client);
      addTearDown(stack.dispose);

      await stack.service.connect(gateway.target);
      await pumpEventQueue();

      final chat = (await stack.service.watchConversations().first).single;
      expect(chat.title, 'After');
      expect(syncRequests, 0);
      expect(
        (await stack.localStore.syncPosition()).conversationCursor,
        'early',
      );
    });
  });
}
