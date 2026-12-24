import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/chat/data/rpc_chat_gateway_client.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/noise/domain/binary_transport_channel.dart';
import 'package:apollo/notifications/data/rpc_push_revocation.dart';
import 'package:apollo/rpc/data/wire_types.g.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:json_rpc_2/json_rpc_2.dart' as json_rpc_2;

import '../../support/memory_transport.dart';
import '../../support/noise_rpc_server.dart';
import '../../support/pairing_fakes.dart';

final class _FakeConnector implements WebSocketTransportConnector {
  const new(this._connect);

  final Future<BinaryTransportChannel> Function(Uri uri) _connect;

  @override
  Future<BinaryTransportChannel> connect(
    Uri uri, {
    required Uint8List handshake,
    String? relayPassword,
  }) => _connect(uri);
}

/// Reaches a Hermes that only speaks newer versions of the protocol.
final class _NewerHermesConnector implements WebSocketTransportConnector {
  const new(this._privateKey, this._target);

  final Uint8List _privateKey;
  final ChatGatewayTarget _target;

  @override
  Future<BinaryTransportChannel> connect(
    Uri uri, {
    required Uint8List handshake,
    String? relayPassword,
  }) async {
    final (client, server) = makeChannelPair();
    unawaited(
      startFakeNoiseRpcServer(
        transport: server,
        responderPrivateKey: _privateKey,
        psk: _target.deviceSecret,
        registerHandlers: (peer) => peer.registerMethod(
          'hello',
          (json_rpc_2.Parameters _) => throw json_rpc_2.RpcException(
            rpcErrorUnsupportedProtocolVersion,
            'Update Apollo',
            data: {
              'reason': rpcReasonUnsupportedProtocolVersion,
              'details': 'Update Apollo',
              'min_protocol_version': 77,
              'max_protocol_version': 78,
            },
          ),
        ),
      ),
    );
    await client.sendBytes(handshake);
    return client;
  }
}

ChatGatewayTarget _buildGatewayTarget(Uint8List publicKey) {
  return ChatGatewayTarget(
    relayUri: Uri.parse('wss://relay.example.com'),
    mailboxId: 'mailbox-123',
    deviceId: 'device-1',
    deviceSecret: Uint8List.fromList(List<int>.filled(32, 7)),
    pluginPublicKey: publicKey,
  );
}

final String _tooLongId = 'a' * 129;
final Map<String, List<String>> _invalidIds = {
  'conversation_id': ['', 'inbox', 'INBOX', _tooLongId, 'a/b', 'a..b'],
  'client_message_id': ['', _tooLongId, 'a/b', 'a..b'],
  'prompt_id': ['', _tooLongId, 'a/b', 'a..b'],
};

typedef _Params = Map<String, Object?>;

Iterable<_Params> _withInvalidIds(_Params valid) sync* {
  for (final MapEntry(key: field, value: ids) in _invalidIds.entries) {
    if (!valid.containsKey(field)) continue;
    for (final id in ids) {
      yield {...valid, field: id};
    }
  }
}

const _Params _prompt = {
  'conversation_id': 'trip',
  'prompt_id': 'ask:1',
  'kind': 'question',
  'timestamp_ms': 1000,
  'question': {
    'question': 'Which day?',
    'choices': <Object>[],
    'multi_select': false,
    'allow_free_text': true,
    'allow_skip': true,
  },
};

void main() {
  group('RpcPushRevocation', () {
    test('should omit the device URI from relay errors', () async {
      final gateway = buildTestPairedGateway();
      final revocation = RpcPushRevocation(
        connectionService: connectionServiceOver(
          _FakeConnector(
            (uri) async => throw RpcTransportException('Failed to reach $uri'),
          ),
        ),
      );

      await expectLater(
        revocation.unregister(gateway),
        throwsA(
          isA<ChatGatewayUnavailableException>()
              .having(
                (error) => error.reason,
                'reason',
                ChatUnreachableReason.relay,
              )
              .having(
                (error) => error.message,
                'message',
                isNot(contains(gateway.deviceId)),
              ),
        ),
      );
    });
  });

  group('RpcChatGatewayClient reachability classification', () {
    test('should classify transport connect failures without relay close codes '
        'as relay unreachable', () async {
      final keys = await generateX25519KeyPair();
      final client = RpcChatGatewayClient(
        connectionService: connectionServiceOver(
          _FakeConnector(
            (uri) async => throw RpcTransportException(
              'failed to connect to relay $uri: Connection refused',
            ),
          ),
        ),
      );

      await expectLater(
        client.connect(_buildGatewayTarget(keys.publicKey)),
        throwsA(
          isA<ChatGatewayUnavailableException>().having(
            (error) => error.reason,
            'reason',
            ChatUnreachableReason.relay,
          ),
        ),
      );
    });

    test('should tell a refused phone apart from an unreachable one', () async {
      final keys = await generateX25519KeyPair();
      final client = RpcChatGatewayClient(
        connectionService: connectionServiceOver(
          _FakeConnector((_) async {
            final (clientChannel, serverChannel) = makeChannelPair();
            clientChannel.closeCode = relayCloseCodeAppRefused;
            await serverChannel.close();
            return clientChannel;
          }),
        ),
      );

      await expectLater(
        client.connect(_buildGatewayTarget(keys.publicKey)),
        throwsA(isA<ChatUnauthorizedException>()),
      );
    });

    test('should name the versions of a Hermes that is too new', () async {
      final keys = await generateX25519KeyPair();
      final target = _buildGatewayTarget(keys.publicKey);
      final client = RpcChatGatewayClient(
        connectionService: connectionServiceOver(
          _NewerHermesConnector(keys.privateKey, target),
        ),
      );

      await expectLater(
        client.connect(target),
        throwsA(
          isA<ChatVersionMismatchException>().having(
            (error) => (
              error.mismatch.appProtocolVersion,
              error.mismatch.pluginMinProtocolVersion,
              error.mismatch.pluginMaxProtocolVersion,
            ),
            'versions',
            (apolloProtocolVersion, 77, 78),
          ),
        ),
      );
      expect(client.connectionState, ChatGatewayConnectionState.disconnected);
    });

    test(
      'should classify relay plugin-offline close codes as Hermes unreachable',
      () async {
        final keys = await generateX25519KeyPair();
        for (final closeCode in const [
          relayCloseCodePluginOffline,
          relayCloseCodePluginConnectTimeout,
          relayCloseCodeTooManyPendingSessions,
        ]) {
          final client = RpcChatGatewayClient(
            connectionService: connectionServiceOver(
              _FakeConnector((_) async {
                final (clientChannel, serverChannel) = makeChannelPair();
                clientChannel.closeCode = closeCode;
                await serverChannel.close();
                return clientChannel;
              }),
            ),
          );

          await expectLater(
            client.connect(_buildGatewayTarget(keys.publicKey)),
            throwsA(
              isA<ChatGatewayUnavailableException>().having(
                (error) => error.reason,
                'reason',
                ChatUnreachableReason.hermes,
              ),
            ),
          );
        }
      },
    );
  });

  group('RpcChatGatewayClient identifiers', () {
    final timestamp = DateTime.utc(1970, 1, 1, 0, 0, 1);
    final prompt = ChatActivePrompt(
      promptId: 'ask:1',
      conversationId: 'trip',
      kind: ChatPromptKind.question,
      timestamp: timestamp,
      question: ChatQuestionPrompt(question: 'Which day?'),
    );

    for (final (method, params, expected) in <(String, _Params, Object)>[
      (
        'turn',
        {
          'conversation_id': 'trip',
          'client_message_id': 'msg-1',
          'status': 'started',
          'timestamp_ms': 1000,
        },
        ChatTurnEvent(
          conversationId: 'trip',
          clientMessageId: 'msg-1',
          status: ChatTurnStatus.started,
          timestamp: timestamp,
        ),
      ),
      (
        'message',
        {
          'conversation_id': 'trip',
          'client_message_id': 'msg-1',
          'role': 'user',
          'content': 'Hi',
          'timestamp_ms': 1000,
        },
        ChatIncomingMessageEvent(
          IncomingChatMessage(
            conversationId: 'trip',
            clientMessageId: 'msg-1',
            role: ChatMessageRole.user,
            content: 'Hi',
            createdAt: timestamp,
          ),
        ),
      ),
      (
        'pending_message',
        {
          'conversation_id': 'trip',
          'client_message_id': 'msg-1',
          'text': 'Hi',
          'is_queued': true,
          'removed': false,
          'attachments': <Object>[],
        },
        isA<ChatPendingMessageEvent>()
            .having((e) => e.message.conversationId, 'conversationId', 'trip')
            .having(
              (e) => e.message.clientMessageId,
              'clientMessageId',
              'msg-1',
            ),
      ),
      (
        'delta',
        {
          'conversation_id': 'trip',
          'delta': 'Hi',
          'reset': false,
          'timestamp_ms': 1000,
        },
        ChatDeltaEvent(
          conversationId: 'trip',
          delta: 'Hi',
          timestamp: timestamp,
        ),
      ),
      (
        'step',
        {
          'conversation_id': 'trip',
          'step_id': 'look',
          'kind': 'tool',
          'status': 'running',
          'timestamp_ms': 1000,
        },
        ChatStepEvent(
          conversationId: 'trip',
          step: ActivityStep(
            stepId: 'look',
            kind: ActivityStepKind.tool,
            status: ActivityStepStatus.running,
            timestamp: timestamp,
          ),
        ),
      ),
      (
        'step_delta',
        {'conversation_id': 'trip', 'step_id': 'look', 'delta': 'Hi'},
        const ChatStepDeltaEvent(
          conversationId: 'trip',
          stepId: 'look',
          delta: 'Hi',
        ),
      ),
      (
        'conversation',
        {'conversation_id': 'trip', 'action': 'deleted', 'timestamp_ms': 1000},
        ChatConversationEvent(
          conversationId: 'trip',
          action: ChatConversationAction.deleted,
          timestamp: timestamp,
        ),
      ),
      (
        'conversation_read',
        {'conversation_id': 'trip', 'through_id': 42},
        const ChatConversationReadEvent(conversationId: 'trip', throughId: 42),
      ),
      ('prompt', _prompt, ChatPromptEvent(prompt)),
      (
        'prompt_closed',
        {
          'conversation_id': 'trip',
          'prompt_id': 'ask:1',
          'kind': 'question',
          'reason': 'answered',
          'timestamp_ms': 1000,
        },
        ChatPromptClosedEvent(
          promptId: 'ask:1',
          conversationId: 'trip',
          kind: ChatPromptKind.question,
          reason: ChatPromptCloseReason.answered,
          timestamp: timestamp,
        ),
      ),
      (
        'screen_request',
        {'conversation_id': 'trip', 'request_id': 'look-1'},
        const ChatScreenRequestEvent(
          requestId: 'look-1',
          conversationId: 'trip',
        ),
      ),
      (
        'phone_action',
        {
          'conversation_id': 'trip',
          'request_id': 'act-1',
          'action': {'kind': 'press_key', 'key': 'back'},
        },
        isA<ChatPhoneActionEvent>().having(
          (e) => e.conversationId,
          'conversationId',
          'trip',
        ),
      ),
    ]) {
      test('should drop $method events with an invalid id', () async {
        final gateway = await connectChat((_) {});
        final event = gateway.client.events.first;

        for (final invalid in _withInvalidIds(params)) {
          gateway.peer.sendNotification(method, invalid);
        }
        gateway.peer.sendNotification(method, params);

        expect(await event, expected);
      });
    }

    test('should leave out synced chats and prompts with an invalid '
        'id', () async {
      const chat = {
        'conversation_id': 'trip',
        'created_at_ms': 1000,
        'updated_at_ms': 1000,
      };
      final gateway = await connectChat((peer) {
        peer.registerMethod(
          'sync',
          (_) => {
            ...emptySyncMetadata,
            'inbox': <Object>[],
            'conversations': [..._withInvalidIds(chat), chat],
            'prompts': [..._withInvalidIds(_prompt), _prompt],
          },
        );
      });

      final snapshot = await gateway.client.sync();

      expect(snapshot.conversations, [
        ChatConversationSummary(
          conversationId: 'trip',
          createdAt: timestamp,
          updatedAt: timestamp,
        ),
      ]);
      expect(snapshot.prompts, [prompt]);
    });

    group('Inbox cards', () {
      const linked = {
        'card_id': 42,
        'content': 'Rain tomorrow',
        'created_at_ms': 1000,
        'is_read': false,
        'conversation_id': 'trip',
        'event_id': 'evt-1',
      };
      final arriving = [..._withInvalidIds(linked), linked];
      InboxCard card(String? conversationId) => InboxCard(
        cardId: 42,
        title: null,
        content: 'Rain tomorrow',
        createdAt: timestamp,
        isRead: false,
        conversationId: conversationId,
      );
      final expected = [
        for (final _ in _invalidIds['conversation_id']!) card(null),
        card('trip'),
      ];

      test('should arrive as events without an invalid linked chat', () async {
        final gateway = await connectChat((_) {});
        final events = gateway.client.events.take(arriving.length).toList();

        for (final params in arriving) {
          gateway.peer.sendNotification('inbox', params);
        }

        expect(await events, [
          for (final card in expected)
            ChatInboxEvent(card: card, eventId: 'evt-1'),
        ]);
      });

      test('should arrive by sync without an invalid linked chat', () async {
        final gateway = await connectChat((peer) {
          peer.registerMethod(
            'sync',
            (_) => {
              ...emptySyncMetadata,
              'conversations': <Object>[],
              'prompts': <Object>[],
              'inbox': arriving,
            },
          );
        });

        expect((await gateway.client.sync()).inbox, expected);
      });
    });

    test('should leave out history messages with an invalid client message '
        'id', () async {
      const message = {
        'message_id': 7,
        'client_message_id': 'msg-1',
        'role': 'user',
        'content': 'Hi',
        'steps': <Object>[],
        'timestamp_ms': 1000,
      };
      final gateway = await connectChat((peer) {
        peer.registerMethod(
          'history',
          (_) => {
            'conversation_id': 'trip',
            'fingerprint': 'f1',
            'has_more': false,
            'unchanged': false,
            'messages': [..._withInvalidIds(message), message],
          },
        );
      });

      final page = await gateway.client.fetchHistory(conversationId: 'trip');

      expect(page.messages, [
        IncomingChatMessage(
          conversationId: 'trip',
          serverMessageId: 7,
          clientMessageId: 'msg-1',
          role: ChatMessageRole.user,
          content: 'Hi',
          createdAt: timestamp,
          steps: const [],
        ),
      ]);
    });
  });
}
