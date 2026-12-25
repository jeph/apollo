import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/chat/data/rpc_chat_gateway_client.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/config/domain/log_level.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/noise/domain/binary_transport_channel.dart';
import 'package:apollo/noise/domain/noise_constants.dart';
import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/notifications/data/rpc_push_revocation.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/rpc/data/json_rpc_client_adapter.dart';
import 'package:apollo/rpc/data/wire_types.g.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:json_rpc_2/json_rpc_2.dart' as json_rpc_2;
import 'package:stream_channel/stream_channel.dart';

import '../support/memory_transport.dart';
import '../support/noise_rpc_server.dart';
import '../support/recording_log_sink.dart';

const Map<String, Object> _completedTool = {
  'conversation_id': 'trip',
  'step_id': 's',
  'kind': 'tool',
  'status': 'completed',
  'timestamp_ms': 40,
  'tool_name': 'search',
  'result': 'café',
};

final class _FakeConnector implements WebSocketTransportConnector {
  new(this._channel);

  final BinaryTransportChannel _channel;
  Uri? connectedUri;

  @override
  Future<BinaryTransportChannel> connect(
    Uri uri, {
    required Uint8List handshake,
    String? relayPassword,
  }) async {
    connectedUri = uri;
    await _channel.sendBytes(handshake);
    return _channel;
  }
}

Future<void> _until(bool Function() condition) async {
  while (!condition()) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

final String _checksum = 'a' * 64;

Future<Uint8List> _download(
  RpcChatGatewayClient client,
  ChatAttachment file, {
  int offset = 0,
}) async {
  final bytes = BytesBuilder();
  await client.downloadAttachment(
    file,
    offset: offset,
    write: (chunk) async => bytes.add(chunk),
  );
  return bytes.takeBytes();
}

const Map<String, Object?> _nothingVisible = {
  'conversation_id': null,
  'previews': <String>[],
};

void main() {
  group('Message search', () {
    test('should map matches from Hermes', () async {
      final connected = await connectChat((peer) {
        peer.registerMethod('search', (json_rpc_2.Parameters params) {
          expect(params.asMap, {'query': 'notice 🇵🇹', 'before_id': 9});
          return {
            'has_more': true,
            'matches': [
              {
                'conversation_id': 'lease',
                'message_id': 7,
                'role': 'user',
                'timestamp_ms': 1700000000000,
                'match_count': 3,
                'snippet': [
                  {'text': 'The ', 'matched': false},
                  {'text': 'notice', 'matched': true},
                ],
              },
            ],
          };
        });
      });

      final page = await connected.client.searchMessages(
        'notice 🇵🇹',
        beforeId: 9,
      );

      expect(page.hasMore, isTrue);
      expect(page.matches, [
        MessageMatch(
          conversationId: 'lease',
          messageId: 7,
          role: ChatMessageRole.user,
          sentAt: DateTime.utc(2023, 11, 14, 22, 13, 20),
          matchCount: 3,
          snippet: const [
            SnippetPart('The '),
            SnippetPart('notice', isMatch: true),
          ],
        ),
      ]);
    });

    test('should stay connected to a plugin without search', () async {
      final connected = await connectChat((_) {});

      await expectLater(
        connected.client.searchMessages('notice'),
        throwsA(isA<ChatGatewayUnavailableException>()),
      );
      expect(
        connected.client.connectionState,
        ChatGatewayConnectionState.connected,
      );
    });
  });

  group('Shared reads over Noise', () {
    test('should report a failed read when the method is missing', () async {
      final gateway = await connectChat((_) {});
      await expectLater(
        gateway.client.readConversation(conversationId: 'trip', throughId: 7),
        throwsA(isA<ChatGatewayUnavailableException>()),
      );
    });
  });

  group('Connection checks', () {
    const waiting = waitingConnectionCheckInterval;
    const quiet = quietConnectionCheckInterval;
    late json_rpc_2.Peer hermes;
    late List<Duration> checks;
    late List<Duration> urgentChecks;
    late JsonRpcClientAdapter client;

    setUp(() {
      final channel = StreamChannelController<String>();
      hermes = json_rpc_2.Peer(channel.foreign);
      checks = [];
      urgentChecks = [];
      client = JsonRpcClientAdapter(
        jsonDocument.bind(channel.local),
        checkConnectionEvery: checks.add,
        checkConnectionNow: urgentChecks.add,
        remoteEnd: () => null,
        log: quietLogger,
      );
      addTearDown(client.close);
    });

    test('should check sooner only while a request is unanswered', () async {
      final reply = Completer<Map<String, Object?>>();
      hermes.registerMethod('commands', (json_rpc_2.Parameters _) {
        return reply.future;
      });
      unawaited(hermes.listen());
      expect(checks, [quiet]);

      final commands = client.commands();
      expect(checks, [quiet, waiting]);
      reply.complete({'commands': <Object?>[]});
      await commands;

      expect(checks, [quiet, waiting, quiet]);
    });

    test('should check sooner while Hermes is working on a reply', () {
      client
        ..setAwaitingReply(awaiting: true)
        ..setAwaitingReply(awaiting: true)
        ..setAwaitingReply(awaiting: false);

      expect(checks, [quiet, waiting, quiet]);
    });

    test('should restart the clock when an upload starts', () async {
      client.shareScreen('look', (
        app: 'Maps',
        image: Uint8List(3),
        elements: null,
      )).ignore();
      await _until(() => checks.length == 2);

      expect(checks, [quiet, quiet]);
    });

    test(
      'should keep checking while looks at the screen get no answer',
      () async {
        for (var look = 1; look <= 2; look++) {
          client.lookAtScreen(Uint8List(3)).ignore();
          await pumpEventQueue();
        }

        expect(checks, [quiet, waiting]);
      },
    );

    test('should be more patient after a network change during a file '
        'transfer', () async {
      final replies = <Completer<Map<String, Object?>>>[];
      for (final method in ['share_screen', 'get_attachment']) {
        hermes.registerMethod(method, (json_rpc_2.Parameters _) {
          replies.add(Completer());
          return replies.last.future;
        });
      }
      unawaited(hermes.listen());
      Future<void> checkDuring(Future<void> transfer) async {
        transfer.ignore();
        final started = replies.length + 1;
        await _until(() => replies.length == started);
        client.checkConnection();
        replies.last.complete({});
        await expectLater(transfer, throwsA(isA<RpcTransportException>()));
      }

      client.checkConnection();
      await checkDuring(
        client.refuseScreen('look', ScreenCaptureFailure.failed),
      );
      await checkDuring(
        client.shareScreen('look', (
          app: 'Maps',
          image: Uint8List(3),
          elements: null,
        )),
      );
      await checkDuring(
        client.downloadAttachment(
          ChatAttachment(
            id: 'a' * 32,
            name: 'a.png',
            mimeType: 'image/png',
            sizeBytes: 3,
          ),
          offset: 0,
          write: (_) async {},
        ),
      );
      client.checkConnection();

      const short = networkChangeCheckInterval;
      expect(urgentChecks, [short, short, waiting, waiting, short]);
    });

    test('should give a slow upload more time', () async {
      final reply = Completer<Map<String, Object?>>();
      hermes.registerMethod('send', (json_rpc_2.Parameters _) => reply.future);
      unawaited(hermes.listen());
      client.setAwaitingReply(awaiting: true);

      final sent = client.send(
        conversationId: 'trip',
        clientMessageId: 'photo',
        text: '',
        attachments: [
          OutgoingAttachment(
            name: 'a.png',
            mimeType: 'image/png',
            bytes: Uint8List(3),
          ),
        ],
      );
      await _until(() => checks.length == 3);
      expect(checks, [quiet, waiting, quiet]);
      reply.complete({
        'conversation_id': 'trip',
        'client_message_id': 'photo',
        'deduplicated': false,
      });
      await sent;

      expect(checks, [quiet, waiting, quiet, waiting]);
    });
  });

  group('The end of a connection', () {
    late RecordingLogSink log;
    late List<Object> uncaught;

    Future<void> endWith(Object? error) async {
      log = RecordingLogSink();
      uncaught = [];
      await runZonedGuarded(() async {
        final channel = StreamChannelController<Object?>();
        final client = JsonRpcClientAdapter(
          channel.local,
          checkConnectionEvery: (_) {},
          checkConnectionNow: (_) {},
          remoteEnd: () => null,
          log: log.logger,
        );
        final commands = expectLater(
          client.commands(),
          throwsA(isA<RpcTransportException>()),
        );
        final events = expectLater(client.events, emitsDone);

        if (error != null) channel.foreign.sink.addError(error);
        unawaited(channel.foreign.sink.close());
        await commands;
        await events;
        await pumpEventQueue();
      }, (error, _) => uncaught.add(error));
    }

    for (final error in const [
      TruncatedMessageException('closed mid-message'),
      RpcTransportException('WebSocket receive failed'),
    ]) {
      test('should be logged once when it is a ${error.runtimeType}', () async {
        await endWith(error);

        final entry = log.entries.single;
        expect(
          entry,
          LogEntry(
            level: LogLevel.warning,
            message: 'The connection to Hermes dropped',
            tag: 'gateway',
            error: error,
            stackTrace: entry.stackTrace,
          ),
        );
        expect(uncaught, isEmpty);
      });
    }

    test('should not be logged when Hermes closed it cleanly', () async {
      await endWith(null);

      expect(log.entries, isEmpty);
      expect(uncaught, isEmpty);
    });

    test('should stay an uncaught error when a message was tampered '
        'with', () async {
      const error = NoiseAuthenticationException('invalid tag');

      await endWith(error);

      expect(uncaught, [error]);
      expect(log.entries, isEmpty);
    });
  });

  group('Session visibility over Noise', () {
    final completed = ChatStepEvent(
      conversationId: 'trip',
      step: ActivityStep(
        stepId: 's',
        kind: ActivityStepKind.tool,
        status: ActivityStepStatus.completed,
        timestamp: DateTime.fromMillisecondsSinceEpoch(40),
        toolName: 'search',
        result: 'café',
      ),
    );

    test(
      'should send ordered updates and deliver activity before replies',
      () async {
        final updates = <Object?>[];
        final gateway = await connectChat((peer) {
          peer
            ..registerMethod(
              'visibility',
              (json_rpc_2.Parameters params) => updates.add(params.value),
            )
            ..registerMethod(
              'commands',
              (json_rpc_2.Parameters _) => {'commands': <Object?>[]},
            );
        });
        gateway.client
          ..setVisibility(conversationId: 'trip', previews: {'train'})
          ..setVisibility(conversationId: null, previews: {})
          ..setVisibility(conversationId: 'train', previews: {});
        await gateway.client.fetchCommands();
        expect(updates, [
          _nothingVisible,
          {
            'conversation_id': 'trip',
            'previews': ['train'],
          },
          _nothingVisible,
          {'conversation_id': 'train', 'previews': <String>[]},
        ]);
        final events = gateway.client.events.take(2).toList();
        gateway.peer
          ..sendNotification('activity', {
            'steps': [_completedTool],
          })
          ..sendNotification('message', {
            'conversation_id': 'trip',
            'role': 'assistant',
            'content': 'Done',
            'timestamp_ms': 42,
          });
        expect(await events, [
          completed,
          ChatIncomingMessageEvent(
            IncomingChatMessage(
              conversationId: 'trip',
              role: ChatMessageRole.assistant,
              content: 'Done',
              createdAt: DateTime.fromMillisecondsSinceEpoch(42),
            ),
          ),
        ]);
      },
    );
  });
  group('Screen sharing over Noise', () {
    final jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0]);

    test('should offer the screen only while it is allowed', () async {
      final updates = <Object?>[];
      final gateway = await connectChat((peer) {
        peer
          ..registerMethod(
            'visibility',
            (json_rpc_2.Parameters params) => updates.add(params.value),
          )
          ..registerMethod(
            'commands',
            (json_rpc_2.Parameters _) => {'commands': <Object?>[]},
          );
      });

      gateway.client
        ..setVisibility(
          conversationId: 'trip',
          previews: {},
          screenConversationId: 'trip',
        )
        ..setVisibility(
          conversationId: 'trip',
          previews: {},
          screenConversationId: 'trip',
          canControlPhone: true,
        )
        ..setVisibility(conversationId: 'trip', previews: {});
      await gateway.client.fetchCommands();

      expect(updates, [
        _nothingVisible,
        {
          'conversation_id': 'trip',
          'previews': <String>[],
          'screen_conversation_id': 'trip',
        },
        {
          'conversation_id': 'trip',
          'previews': <String>[],
          'screen_conversation_id': 'trip',
          'can_control_phone': true,
        },
        {'conversation_id': 'trip', 'previews': <String>[]},
      ]);
    });

    test('should say all of it again after reconnecting', () async {
      final updates = <Object?>[];
      final gateway = await connectChat((peer) {
        peer
          ..registerMethod(
            'visibility',
            (json_rpc_2.Parameters params) => updates.add(params.value),
          )
          ..registerMethod(
            'commands',
            (json_rpc_2.Parameters _) => {'commands': <Object?>[]},
          );
      });
      const offer = {
        'conversation_id': null,
        'previews': <String>[],
        'screen_conversation_id': 'trip',
        'can_control_phone': true,
        'telling_conversation_id': 'trip',
      };
      gateway.client.setVisibility(
        conversationId: null,
        previews: {},
        screenConversationId: 'trip',
        canControlPhone: true,
        tellingConversationId: 'trip',
      );
      await gateway.client.fetchCommands();

      final dropped = gateway.client.connectionStates.firstWhere(
        (state) => state == ChatGatewayConnectionState.disconnected,
      );
      await gateway.peer.close();
      await dropped;
      await gateway.client.fetchCommands();

      expect(updates, [_nothingVisible, offer, offer]);
    });

    test('should say after reconnecting that a call has ended', () async {
      final updates = <Object?>[];
      final gateway = await connectChat((peer) {
        peer
          ..registerMethod(
            'visibility',
            (json_rpc_2.Parameters params) => updates.add(params.value),
          )
          ..registerMethod(
            'commands',
            (json_rpc_2.Parameters _) => {'commands': <Object?>[]},
          );
      });
      gateway.client.setVisibility(
        conversationId: null,
        previews: {},
        tellingConversationId: 'trip',
      );
      await gateway.client.fetchCommands();

      final dropped = gateway.client.connectionStates.firstWhere(
        (state) => state == ChatGatewayConnectionState.disconnected,
      );
      await gateway.peer.close();
      await dropped;
      gateway.client.setVisibility(conversationId: null, previews: {});
      await gateway.client.fetchCommands();

      expect(updates, [
        _nothingVisible,
        {
          'conversation_id': null,
          'previews': <String>[],
          'telling_conversation_id': 'trip',
        },
        _nothingVisible,
      ]);
    });

    test('should say what the user has seen and what stayed unread', () async {
      final acknowledged = <Object?>[];
      final gateway = await connectChat((peer) {
        peer.registerMethod('ack', (json_rpc_2.Parameters params) {
          acknowledged.add(params.value);
          return {'ok': true};
        });
      });

      await gateway.client.acknowledge(eventId: 'seen');
      await gateway.client.acknowledge(eventId: 'skipped', isSeen: false);

      expect(acknowledged, [
        {'event_id': 'seen'},
        {'event_id': 'skipped', 'is_seen': false},
      ]);
    });

    test('should deliver requests and ignore what it cannot read', () async {
      final gateway = await connectChat((_) {});
      final events = gateway.client.events.take(2).toList();

      gateway.peer
        ..sendNotification('screen_request', {'request_id': 'look-0'})
        ..sendNotification('screen_request', {
          'request_id': 'look-1',
          'conversation_id': 'trip',
        })
        ..sendNotification('screen_request', {
          'request_id': 'look-2',
          'conversation_id': 'train',
          'picture': false,
          'elements': true,
          'future_field': {'zoom': 2},
        });

      expect(await events, [
        const ChatScreenRequestEvent(
          requestId: 'look-1',
          conversationId: 'trip',
        ),
        const ChatScreenRequestEvent(
          requestId: 'look-2',
          conversationId: 'train',
          picture: false,
          elements: true,
        ),
      ]);
      expect(
        gateway.client.connectionState,
        ChatGatewayConnectionState.connected,
      );
    });

    test('should send pictures and report if Hermes accepted them', () async {
      final answers = <Object?>[];
      final gateway = await connectChat((peer) {
        peer.registerMethod('share_screen', (json_rpc_2.Parameters params) {
          answers.add(params.value);
          return {
            'accepted': params['request_id'].asString == 'look-1',
            'future_field': 'ignored',
          };
        });
      });

      expect(
        await gateway.client.shareScreen('look-1', (
          image: jpeg,
          app: 'Café 🚀',
          elements: null,
        )),
        isTrue,
      );
      expect(
        await gateway.client.shareScreen('expired', (
          image: jpeg,
          app: null,
          elements: null,
        )),
        isFalse,
      );
      expect(answers, [
        {'request_id': 'look-1', 'app': 'Café 🚀', 'data': jpeg},
        {'request_id': 'expired', 'data': jpeg},
      ]);
    });

    test('should send elements with or without a picture', () async {
      final answers = <Object?>[];
      final gateway = await connectChat((peer) {
        peer.registerMethod('share_screen', (json_rpc_2.Parameters params) {
          answers.add(params.value);
          return {'accepted': true};
        });
      });

      await gateway.client.shareScreen('both', (
        image: jpeg,
        app: 'Clock',
        elements: '[1] button "Add alarm"',
      ));
      await gateway.client.shareScreen('elements', (
        image: null,
        app: null,
        elements: '[2] switch "Wi-Fi" on',
      ));

      expect(answers, [
        {
          'request_id': 'both',
          'app': 'Clock',
          'data': jpeg,
          'elements': '[1] button "Add alarm"',
        },
        {'request_id': 'elements', 'elements': '[2] switch "Wi-Fi" on'},
      ]);
    });

    for (final (reason, error) in [
      (ScreenCaptureFailure.closed, 'closed'),
      (ScreenCaptureFailure.denied, 'denied'),
      (ScreenCaptureFailure.blocked, 'blocked'),
      (ScreenCaptureFailure.failed, 'failed'),
    ]) {
      test('should tell Hermes that the look was $error', () async {
        Object? answer;
        final gateway = await connectChat((peer) {
          peer.registerMethod('share_screen', (json_rpc_2.Parameters params) {
            answer = params.value;
            return {'accepted': true};
          });
        });

        expect(await gateway.client.refuseScreen('look-1', reason), isTrue);
        expect(answer, {'request_id': 'look-1', 'error': error});
      });
    }

    test('should refuse a picture over the limit before sending it', () async {
      final sizes = <int>[];
      final gateway = await connectChat((peer) {
        peer.registerMethod('share_screen', (json_rpc_2.Parameters params) {
          sizes.add((params['data'].value as Uint8List).length);
          return {'accepted': true};
        });
      });

      await expectLater(
        gateway.client.shareScreen('look-1', (
          image: Uint8List(1024 * 1024 + 1),
          app: null,
          elements: null,
        )),
        throwsA(isA<ChatSendRejectedException>()),
      );
      expect(
        await gateway.client.shareScreen('look-1', (
          image: Uint8List(1024 * 1024),
          app: null,
          elements: null,
        )),
        isTrue,
      );
      expect(sizes, [1024 * 1024]);
    });

    test('should report a dropped connection without reconnecting', () async {
      var connections = 0;
      final gateway = await connectChat((peer) {
        connections++;
        peer.registerMethod('share_screen', (json_rpc_2.Parameters _) async {
          await peer.close();
          return {'accepted': true};
        });
      });

      await expectLater(
        gateway.client.shareScreen('look-1', (
          image: jpeg,
          app: null,
          elements: null,
        )),
        throwsA(isA<ChatGatewayUnavailableException>()),
      );
      await expectLater(
        gateway.client.refuseScreen('look-1', ScreenCaptureFailure.failed),
        throwsA(isA<ChatGatewayUnavailableException>()),
      );
      expect(connections, 1);
    });

    test('should stay connected after an unknown error from Hermes', () async {
      final gateway = await connectChat((peer) {
        peer.registerMethod('share_screen', (json_rpc_2.Parameters _) {
          throw json_rpc_2.RpcException(
            -32099,
            'Not now',
            data: {'reason': 'future_reason', 'details': 'Not now'},
          );
        });
      });

      await expectLater(
        gateway.client.shareScreen('look-1', (
          image: jpeg,
          app: null,
          elements: null,
        )),
        throwsA(isA<ChatGatewayUnavailableException>()),
      );
      expect(
        gateway.client.connectionState,
        ChatGatewayConnectionState.connected,
      );
    });
  });

  group('Attachments over Noise', () {
    const file = ChatAttachment(
      id: '0123456789abcdef0123456789abcdef',
      name: 'café.png',
      mimeType: 'image/png',
      sizeBytes: 3,
    );
    const metadata = {
      'id': '0123456789abcdef0123456789abcdef',
      'name': 'café.png',
      'mime_type': 'image/png',
      'size_bytes': 3,
    };

    test(
      'should upload a file without text and keep its deduplication receipt',
      () async {
        final requests = <Object?>[];
        final gateway = await connectChat((peer) {
          peer.registerMethod('send', (json_rpc_2.Parameters params) {
            requests.add(params.asMap);
            return const {
              'conversation_id': 'thread',
              'client_message_id': 'post',
              'deduplicated': true,
              'attachments': [metadata],
            };
          });
        });

        final receipt = await gateway.client.sendMessage(
          conversationId: 'thread',
          clientMessageId: 'post',
          text: '',
          attachments: [
            OutgoingAttachment(
              name: file.name,
              mimeType: file.mimeType,
              bytes: Uint8List.fromList([0, 255, 128]),
            ),
          ],
        );

        expect(requests, [
          {
            'conversation_id': 'thread',
            'client_message_id': 'post',
            'text': '',
            'attachments': [
              {
                'name': 'café.png',
                'mime_type': 'image/png',
                'size_bytes': 3,
                'inline_image': false,
              },
            ],
            'data': [0, 255, 128],
          },
        ]);
        expect(
          receipt,
          ChatSendReceipt(
            conversationId: 'thread',
            clientMessageId: 'post',
            deduplicated: true,
            attachments: const [file],
          ),
        );
      },
    );

    test(
      'should resolve live and history files by opaque ID on demand',
      () async {
        const message = {
          'role': 'assistant',
          'message_id': 7,
          'content': '',
          'timestamp_ms': 1700000000123,
          'attachments': [
            {...metadata, 'inline_image': true},
          ],
        };
        final downloads = <Object?>[];
        final gateway = await connectChat((peer) {
          peer
            ..registerMethod(
              'history',
              (json_rpc_2.Parameters _) => const {
                'conversation_id': 'thread',
                'messages': [
                  {...message, 'steps': <Object?>[]},
                ],
                'fingerprint': 'v2:example',
                'has_more': false,
                'unchanged': false,
              },
            )
            ..registerMethod('get_attachment', (json_rpc_2.Parameters params) {
              downloads.add(params.asMap);
              return {
                'data': Uint8List.fromList([0, 255, 128]),
                'file_sha256': _checksum,
              };
            });
        });
        final event = gateway.client.events.first;
        gateway.peer
          ..sendNotification('message', {
            ...message,
            'conversation_id': 'thread',
            'attachments': [
              {...metadata, 'name': '../private.png'},
            ],
          })
          ..sendNotification('message', {
            ...message,
            'conversation_id': 'thread',
          });

        final incoming = IncomingChatMessage(
          conversationId: 'thread',
          serverMessageId: 7,
          role: ChatMessageRole.assistant,
          content: '',
          createdAt: DateTime.utc(2023, 11, 14, 22, 13, 20, 123),
          attachments: const [
            ChatAttachment(
              id: '0123456789abcdef0123456789abcdef',
              name: 'café.png',
              mimeType: 'image/png',
              sizeBytes: 3,
              inlineImage: true,
            ),
          ],
        );
        expect(await event, ChatIncomingMessageEvent(incoming));
        final page = await gateway.client.fetchHistory(
          conversationId: 'thread',
        );
        expect(page.messages, [incoming.withSteps(const [])]);
        expect(downloads, isEmpty);
        expect(
          await _download(
            gateway.client,
            page.messages.single.attachments.single,
          ),
          [0, 255, 128],
        );
        expect(downloads, [
          {'id': file.id, 'offset': 0},
        ]);
      },
    );

    for (final (problem, data) in [
      ('empty', Uint8List(0)),
      ('too short', Uint8List(2)),
      ('too long', Uint8List(4)),
      ('without a checksum', Uint8List(3)),
    ]) {
      test('should reject a download that is $problem', () async {
        final gateway = await connectChat((peer) {
          peer.registerMethod(
            'get_attachment',
            (json_rpc_2.Parameters _) => {'data': data},
          );
        });
        await expectLater(
          _download(gateway.client, file),
          throwsA(isA<ChatAttachmentUnavailableException>()),
        );
      });
    }

    test(
      'should keep a full chunk inline across multiple encrypted frames',
      () async {
        final uploads = <Object?>[];
        final bytes = Uint8List(rpcAttachmentChunkBytes)
          ..first = 254
          ..last = 192;
        final gateway = await connectChat((peer) {
          late Uint8List received;
          peer
            ..registerMethod('send', (json_rpc_2.Parameters params) {
              received = params['data'].value as Uint8List;
              uploads.add(params['attachments'][0].asMap['inline_image']);
              return {
                'conversation_id': 'thread',
                'client_message_id': 'post',
                'deduplicated': false,
                'attachments': [
                  {...metadata, 'size_bytes': bytes.length},
                ],
              };
            })
            ..registerMethod(
              'get_attachment',
              (json_rpc_2.Parameters _) => {
                'data': received,
                'file_sha256': _checksum,
              },
            );
        });
        final receipt = await gateway.client.sendMessage(
          conversationId: 'thread',
          clientMessageId: 'post',
          text: 'caption',
          attachments: [
            OutgoingAttachment(
              name: file.name,
              mimeType: file.mimeType,
              bytes: bytes,
              inlineImage: true,
            ),
          ],
        );
        expect(uploads, [true]);
        final retrieved = await _download(
          gateway.client,
          receipt.attachments.single,
        );
        expect(retrieved, bytes);
      },
    );

    for (final (:uploaded, :sent, :description) in [
      (
        uploaded: 2 * rpcAttachmentChunkBytes,
        sent: [2 * rpcAttachmentChunkBytes],
        description: 'continue an interrupted upload from the missing chunk',
      ),
      (
        uploaded: 2 * rpcAttachmentChunkBytes + 3,
        sent: <int>[],
        description: 'only send the message when every chunk had arrived',
      ),
      (
        uploaded: 5,
        sent: [0, rpcAttachmentChunkBytes, 2 * rpcAttachmentChunkBytes],
        description: 'start over when Hermes stopped inside a chunk',
      ),
    ]) {
      test('should $description', () async {
        final offsets = <int>[];
        var messages = 0;
        final gateway = await connectChat((peer) {
          peer
            ..registerMethod('upload_offset', (json_rpc_2.Parameters params) {
              expect(params.asMap, {'client_message_id': 'post'});
              return {'next_offset': uploaded};
            })
            ..registerMethod('upload_chunk', (json_rpc_2.Parameters params) {
              final offset = params['offset'].asInt;
              offsets.add(offset);
              final data = params['data'].value as Uint8List;
              return {'next_offset': offset + data.length};
            })
            ..registerMethod('send', (json_rpc_2.Parameters _) {
              messages++;
              return {
                'conversation_id': 'thread',
                'client_message_id': 'post',
                'deduplicated': false,
              };
            });
        });

        await gateway.client.sendMessage(
          conversationId: 'thread',
          clientMessageId: 'post',
          text: '',
          attachments: [
            OutgoingAttachment(
              name: 'a.bin',
              mimeType: 'application/octet-stream',
              bytes: Uint8List(rpcAttachmentChunkBytes),
            ),
            OutgoingAttachment(
              name: 'b.bin',
              mimeType: 'application/octet-stream',
              bytes: Uint8List(rpcAttachmentChunkBytes + 3),
            ),
          ],
          resumeUpload: true,
        );

        expect(offsets, sent);
        expect(messages, 1);
      });
    }

    test('should round-trip a large file with a partial last chunk', () async {
      final bytes = Uint8List(rpcAttachmentChunkBytes + 3)
        ..first = 254
        ..[rpcAttachmentChunkBytes - 1] = 71
        ..[rpcAttachmentChunkBytes] = 128
        ..last = 255;
      final chunks = <int, Uint8List>{};
      final uploads = <Object?>[];
      final downloads = <Object?>[];
      final gateway = await connectChat((peer) {
        peer
          ..registerMethod('upload_chunk', (json_rpc_2.Parameters params) {
            final offset = params['offset'].asInt;
            final data = params['data'].value as Uint8List;
            chunks[offset] = data;
            final size = data.length;
            uploads.add((params['client_message_id'].asString, offset, size));
            return {'next_offset': offset + size};
          })
          ..registerMethod('send', (json_rpc_2.Parameters params) {
            uploads.add(params.asMap);
            return {
              'conversation_id': 'thread',
              'client_message_id': 'post',
              'deduplicated': false,
              'attachments': [
                {...metadata, 'size_bytes': bytes.length},
              ],
            };
          })
          ..registerMethod('get_attachment', (json_rpc_2.Parameters params) {
            downloads.add(params.asMap);
            return {
              'data': chunks[params['offset'].asInt],
              'file_sha256': _checksum,
            };
          });
      });

      final receipt = await gateway.client.sendMessage(
        conversationId: 'thread',
        clientMessageId: 'post',
        text: 'caption',
        inboxCardId: 7,
        canShowScreen: true,
        canControlPhone: true,
        attachments: [
          OutgoingAttachment(
            name: file.name,
            mimeType: file.mimeType,
            bytes: bytes,
          ),
        ],
      );
      final retrieved = await _download(
        gateway.client,
        receipt.attachments.single,
      );

      expect(uploads, [
        ('post', 0, rpcAttachmentChunkBytes),
        ('post', rpcAttachmentChunkBytes, 3),
        {
          'conversation_id': 'thread',
          'client_message_id': 'post',
          'text': 'caption',
          'inbox_card_id': 7,
          'can_show_screen': true,
          'can_control_phone': true,
          'attachments': [
            {
              'name': file.name,
              'mime_type': file.mimeType,
              'size_bytes': bytes.length,
              'sha256': sha256.convert(bytes).toString(),
              'inline_image': false,
            },
          ],
        },
      ]);
      expect(downloads, [
        {'id': file.id, 'offset': 0},
        {'id': file.id, 'offset': rpcAttachmentChunkBytes},
      ]);
      expect(retrieved, bytes);
    });

    test(
      'should serialize staged sends even after a chunk is rejected',
      () async {
        final requests = <Object?>[];
        final gateway = await connectChat((peer) {
          peer
            ..registerMethod('upload_chunk', (json_rpc_2.Parameters params) {
              final offset = params['offset'].asInt;
              final data = params['data'].value as Uint8List;
              final id = params['client_message_id'].asString;
              requests.add((id, offset, data.length, data.first));
              if (id == 'rejected') {
                throw json_rpc_2.RpcException(-32602, 'Bad upload');
              }
              return {'next_offset': offset + data.length};
            })
            ..registerMethod('send', (json_rpc_2.Parameters params) {
              final id = params['client_message_id'].asString;
              requests.add({id: params['attachments'].asList});
              return {
                'conversation_id': 'thread',
                'client_message_id': id,
                'deduplicated': false,
              };
            });
        });
        final files = [
          OutgoingAttachment(
            name: 'a.txt',
            mimeType: 'text/plain',
            bytes: Uint8List.fromList([65, 66]),
          ),
          OutgoingAttachment(
            name: file.name,
            mimeType: file.mimeType,
            bytes: Uint8List(rpcAttachmentChunkBytes)..first = 99,
            inlineImage: true,
          ),
        ];
        Future<ChatSendReceipt> send(String id) => gateway.client.sendMessage(
          conversationId: 'thread',
          clientMessageId: id,
          text: '',
          attachments: files,
        );

        final manifest = [
          {
            'name': 'a.txt',
            'mime_type': 'text/plain',
            'size_bytes': 2,
            'sha256': sha256.convert(files[0].bytes).toString(),
            'inline_image': false,
          },
          {
            'name': 'café.png',
            'mime_type': 'image/png',
            'size_bytes': rpcAttachmentChunkBytes,
            'sha256': sha256.convert(files[1].bytes).toString(),
            'inline_image': true,
          },
        ];

        await Future.wait<void>([
          expectLater(
            send('rejected'),
            throwsA(isA<ChatSendRejectedException>()),
          ),
          send('one'),
          send('two'),
        ]);

        expect(requests, [
          ('rejected', 0, 2, 65),
          ('rejected', 2, rpcAttachmentChunkBytes, 99),
          {'rejected': manifest},
          ('one', 0, 2, 65),
          ('one', 2, rpcAttachmentChunkBytes, 99),
          {'one': manifest},
          ('two', 0, 2, 65),
          ('two', 2, rpcAttachmentChunkBytes, 99),
          {'two': manifest},
        ]);
      },
    );

    test('should fail the send on an unexpected next offset', () async {
      final gateway = await connectChat((peer) {
        peer
          ..registerMethod(
            'upload_chunk',
            (json_rpc_2.Parameters _) => {'next_offset': 1},
          )
          ..registerMethod(
            'send',
            (json_rpc_2.Parameters _) => {
              'conversation_id': 'thread',
              'client_message_id': 'post',
              'deduplicated': false,
            },
          );
      });

      await expectLater(
        gateway.client.sendMessage(
          conversationId: 'thread',
          clientMessageId: 'post',
          text: '',
          attachments: [
            OutgoingAttachment(
              name: 'a.txt',
              mimeType: 'text/plain',
              bytes: Uint8List.fromList([65]),
            ),
            OutgoingAttachment(
              name: file.name,
              mimeType: file.mimeType,
              bytes: Uint8List(rpcAttachmentChunkBytes),
            ),
          ],
        ),
        throwsA(isA<ChatGatewayUnavailableException>()),
      );
    });

    test('should upload several chunks at once and send without waiting for '
        'their receipts', () async {
      const chunks = maxInFlightAttachmentChunks + 2;
      final receipts = <Completer<Map<String, Object?>>>[];
      final sent = Completer<void>();
      final gateway = await connectChat((peer) {
        peer
          ..registerMethod('upload_chunk', (json_rpc_2.Parameters params) {
            expect(
              params['offset'].asInt,
              receipts.length * rpcAttachmentChunkBytes,
            );
            receipts.add(Completer());
            return receipts.last.future;
          })
          ..registerMethod('send', (json_rpc_2.Parameters _) {
            sent.complete();
            return {
              'conversation_id': 'thread',
              'client_message_id': 'post',
              'deduplicated': false,
            };
          });
      });

      final receipt = gateway.client.sendMessage(
        conversationId: 'thread',
        clientMessageId: 'post',
        text: '',
        attachments: [
          OutgoingAttachment(
            name: file.name,
            mimeType: file.mimeType,
            bytes: Uint8List(chunks * rpcAttachmentChunkBytes),
          ),
        ],
      );
      await _until(() => receipts.length == maxInFlightAttachmentChunks);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(receipts, hasLength(maxInFlightAttachmentChunks));

      void acknowledge(int index) => receipts[index].complete({
        'next_offset': (index + 1) * rpcAttachmentChunkBytes,
      });
      acknowledge(0);
      acknowledge(1);
      await sent.future;
      for (var index = 2; index < chunks; index++) {
        acknowledge(index);
      }

      expect((await receipt).clientMessageId, 'post');
    });

    test(
      'should download several chunks at once and write them in order',
      () async {
        const chunks = maxInFlightAttachmentChunks + 2;
        final bytes = Uint8List.fromList([
          for (var i = 0; i < chunks; i++)
            ...Uint8List(rpcAttachmentChunkBytes)..first = i,
          7,
        ]);
        final replies = <int, Completer<Map<String, Object?>>>{};
        final gateway = await connectChat((peer) {
          peer.registerMethod(
            'get_attachment',
            (json_rpc_2.Parameters params) =>
                (replies[params['offset'].asInt] = Completer()).future,
          );
        });

        final download = _download(
          gateway.client,
          ChatAttachment(
            id: file.id,
            name: file.name,
            mimeType: file.mimeType,
            sizeBytes: bytes.length,
          ),
        );
        await _until(() => replies.length == maxInFlightAttachmentChunks);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(replies, hasLength(maxInFlightAttachmentChunks));

        for (var answered = 0; answered <= chunks;) {
          final waiting = replies.entries
              .where((entry) => !entry.value.isCompleted)
              .toList()
              .reversed;
          for (final MapEntry(key: offset, :value) in waiting) {
            final end = (offset + rpcAttachmentChunkBytes).clamp(
              0,
              bytes.length,
            );
            value.complete({
              'data': Uint8List.sublistView(bytes, offset, end),
              'file_sha256': _checksum,
            });
            answered++;
          }
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }

        expect(await download, bytes);
      },
    );

    test('should share the chunks in flight between files so that messages '
        'do not wait behind all of them', () async {
      final waiting = <String, List<Completer<Map<String, Object?>>>>{};
      int inFlight() => waiting.values.fold(0, (sum, it) => sum + it.length);
      final gateway = await connectChat((peer) {
        peer.registerMethod('get_attachment', (json_rpc_2.Parameters params) {
          final reply = Completer<Map<String, Object?>>();
          (waiting[params['id'].asString] ??= []).add(reply);
          return reply.future;
        });
      });
      final photos = [for (final letter in 'abcdef'.split('')) letter * 32];

      final downloads = Future.wait([
        for (final id in photos)
          _download(
            gateway.client,
            ChatAttachment(
              id: id,
              name: 'photo.jpg',
              mimeType: 'image/jpeg',
              sizeBytes: 2 * rpcAttachmentChunkBytes,
            ),
          ),
      ]);
      var answered = 0;
      while (answered < photos.length * 2) {
        final left = photos.length * 2 - answered;
        final expected = left < maxInFlightAttachmentChunks
            ? left
            : maxInFlightAttachmentChunks;
        await _until(() => inFlight() >= expected);
        await Future<void>.delayed(const Duration(milliseconds: 5));
        expect(inFlight(), expected);
        waiting.values.firstWhere((it) => it.isNotEmpty).removeAt(0).complete({
          'data': Uint8List(rpcAttachmentChunkBytes),
          'file_sha256': _checksum,
        });
        answered++;
      }

      expect(
        (await downloads).map((bytes) => bytes.length),
        everyElement(2 * rpcAttachmentChunkBytes),
      );
    });

    test('should reject a truncated final chunk', () async {
      final gateway = await connectChat((peer) {
        peer.registerMethod('get_attachment', (json_rpc_2.Parameters params) {
          return {
            'data': Uint8List(
              params['offset'].asInt == 0 ? rpcAttachmentChunkBytes : 2,
            ),
            'file_sha256': _checksum,
          };
        });
      });

      await expectLater(
        _download(
          gateway.client,
          ChatAttachment(
            id: file.id,
            name: file.name,
            mimeType: file.mimeType,
            sizeBytes: rpcAttachmentChunkBytes + 3,
          ),
        ),
        throwsA(isA<ChatAttachmentUnavailableException>()),
      );
    });

    test('should continue a dropped download from the missing chunk', () async {
      final bytes = Uint8List.fromList([
        for (var i = 0; i < 3; i++)
          ...Uint8List(rpcAttachmentChunkBytes)..first = i,
        7,
      ]);
      final requested = <int>[];
      var dropped = false;
      final gateway = await connectChat((peer) {
        peer.registerMethod('get_attachment', (json_rpc_2.Parameters params) {
          final offset = params['offset'].asInt;
          requested.add(offset);
          if (!dropped && offset == 2 * rpcAttachmentChunkBytes) {
            dropped = true;
            unawaited(peer.close());
            return Completer<Map<String, Object?>>().future;
          }
          final end = (offset + rpcAttachmentChunkBytes).clamp(0, bytes.length);
          return {
            'data': Uint8List.sublistView(bytes, offset, end),
            'file_sha256': _checksum,
          };
        });
      });

      final download = _download(
        gateway.client,
        ChatAttachment(
          id: file.id,
          name: file.name,
          mimeType: file.mimeType,
          sizeBytes: bytes.length,
        ),
      );
      await _until(
        () =>
            gateway.client.connectionState ==
            ChatGatewayConnectionState.disconnected,
      );
      final beforeReconnect = requested.length;
      await gateway.reconnect();

      expect(await download, bytes);
      expect(requested.skip(beforeReconnect), isNot(contains(0)));
    });

    test('should not reconnect when Hermes fails to read a file', () async {
      var requests = 0;
      final gateway = await connectChat((peer) {
        peer.registerMethod('get_attachment', (json_rpc_2.Parameters _) {
          requests++;
          throw json_rpc_2.RpcException(-32000, 'Server error');
        });
      });

      await expectLater(
        _download(gateway.client, file),
        throwsA(isA<ChatGatewayUnavailableException>()),
      );

      expect(requests, 1);
      expect(
        gateway.client.connectionState,
        ChatGatewayConnectionState.connected,
      );
    });

    test('should give up when every new connection drops at once', () async {
      var requests = 0;
      final gateway = await connectChat((peer) {
        peer.registerMethod('get_attachment', (json_rpc_2.Parameters _) {
          requests++;
          unawaited(peer.close());
          return Completer<Map<String, Object?>>().future;
        });
      });
      var finished = false;
      final download = expectLater(
        _download(gateway.client, file).whenComplete(() => finished = true),
        throwsA(isA<ChatGatewayUnavailableException>()),
      );
      while (!finished) {
        if (gateway.client.connectionState ==
            ChatGatewayConnectionState.disconnected) {
          await gateway.reconnect();
        }
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }

      await download;
      expect(requests, maxStalledDownloadAttempts);
    });

    test('should leave the gateway connected after a missing file', () async {
      final gateway = await connectChat((peer) {
        peer.registerMethod('get_attachment', (json_rpc_2.Parameters _) {
          throw json_rpc_2.RpcException(
            -32004,
            'missing',
            data: {'reason': 'not_found', 'details': 'Attachment not found'},
          );
        });
      });
      await expectLater(
        _download(gateway.client, file),
        throwsA(isA<ChatAttachmentUnavailableException>()),
      );
      expect(
        gateway.client.connectionState,
        ChatGatewayConnectionState.connected,
      );
    });
  });

  group('Push authorization over Noise', () {
    const fid = 'cABCDEFGHIJKLMNOPQRSTU';
    final requestId = 'A' * 43;
    final challenge = 'B' * 42 + 'E';

    PushChannel channel(RpcChatGatewayClient client) =>
        client.pushChannel(mailboxId: 'mbx-inbox', deviceId: 'dev-1')!;

    test(
      'should verify a phone and clear its authorization on the same session',
      () async {
        final calls = <Object?>[];
        final gateway = await connectChat((peer) {
          peer
            ..registerMethod('begin_push', (json_rpc_2.Parameters p) {
              calls.add(p.asMap);
              return {'authorized': false};
            })
            ..registerMethod('confirm_push', (json_rpc_2.Parameters p) {
              calls.add(p.asMap);
              return <String, Object?>{};
            })
            ..registerMethod('clear_push', (json_rpc_2.Parameters p) {
              calls.add(p.asMap);
              return <String, Object?>{};
            });
        });
        final push = channel(gateway.client);
        expect(await push.beginPush(fid: fid, requestId: requestId), isFalse);
        await push.confirmPush(
          fid: fid,
          requestId: requestId,
          challenge: challenge,
        );
        await push.clearPush();
        expect(calls, [
          {'fid': fid, 'request_id': requestId},
          {'fid': fid, 'request_id': requestId, 'challenge': challenge},
          <String, Object?>{},
        ]);
      },
    );

    test(
      'should never give another pairing access to a push session',
      () async {
        final gateway = await connectChat((_) {});
        expect(
          gateway.client.pushChannel(mailboxId: 'mbx-other', deviceId: 'dev-1'),
          isNull,
        );
        expect(
          gateway.client.pushChannel(mailboxId: 'mbx-inbox', deviceId: 'dev-2'),
          isNull,
        );
      },
    );

    test('should reject a malformed answer without closing chat', () async {
      final gateway = await connectChat((peer) {
        peer.registerMethod(
          'begin_push',
          (json_rpc_2.Parameters _) => {'authorized': 'true'},
        );
      });
      await expectLater(
        channel(gateway.client).beginPush(fid: fid, requestId: requestId),
        throwsA(isA<ChatGatewayUnavailableException>()),
      );
      expect(
        gateway.client.connectionState,
        ChatGatewayConnectionState.connected,
      );
    });

    test('should reject nonempty push acknowledgements', () async {
      final gateway = await connectChat((peer) {
        peer
          ..registerMethod(
            'confirm_push',
            (json_rpc_2.Parameters _) => {'ok': true},
          )
          ..registerMethod(
            'clear_push',
            (json_rpc_2.Parameters _) => {'ok': true},
          );
      });
      final push = channel(gateway.client);
      await expectLater(
        push.confirmPush(fid: fid, requestId: requestId, challenge: challenge),
        throwsA(isA<ChatGatewayUnavailableException>()),
      );
      await expectLater(
        push.clearPush(),
        throwsA(isA<ChatGatewayUnavailableException>()),
      );
    });

    test('should keep a rejected challenge out of error details', () async {
      final gateway = await connectChat((peer) {
        peer.registerMethod('confirm_push', (json_rpc_2.Parameters _) {
          throw json_rpc_2.RpcException(
            -32602,
            'Invalid $challenge',
            data: {
              'reason': 'invalid_params',
              'details': 'Rejected $challenge',
            },
          );
        });
      });
      await expectLater(
        channel(gateway.client)
            .confirmPush(fid: fid, requestId: requestId, challenge: challenge),
        throwsA(
          isA<ChatGatewayUnavailableException>().having(
            (error) => error.message,
            'description',
            isNot(contains(challenge)),
          ),
        ),
      );
    });
  });

  group('RpcPushRevocation', () {
    Future<void> revoke(
      Map<String, bool> Function() reply,
      Matcher outcome,
    ) async {
      final keys = await generateX25519KeyPair();
      final gateway = PairedGateway(
        relayUri: Uri.parse('https://relay.example.com/base'),
        mailboxId: 'paired-mailbox',
        pluginPublicKey: keys.publicKey,
        deviceId: 'old-device',
        deviceSecret: Uint8List.fromList(List<int>.filled(32, 7)),
        previewKey: Uint8List(32),
        gatewayFingerprint: '3F9AC21B77E04D18',
        deviceName: 'Old phone',
      );
      final (clientTransport, serverTransport) = makeChannelPair();
      final connector = _FakeConnector(clientTransport);
      final calls = <Object?>[];
      final server = startFakeNoiseRpcServer(
        transport: serverTransport,
        responderPrivateKey: keys.privateKey,
        psk: gateway.deviceSecret,
        registerHandlers: (peer) {
          peer
            ..registerMethod('hello', helloReply)
            ..registerMethod('clear_push', (json_rpc_2.Parameters p) {
              calls.add(p.asMap);
              return reply();
            });
        },
      );
      final revocation = RpcPushRevocation(
        connectionService: connectionServiceOver(connector),
      );

      await expectLater(revocation.unregister(gateway), outcome);

      expect(
        connector.connectedUri,
        Uri.parse(
          'wss://relay.example.com/base/v2/app/paired-mailbox'
          '?device_id=old-device',
        ),
      );
      expect(calls, [<String, Object?>{}]);
      await (await server).done;
      expect(clientTransport.closed, isTrue);
    }

    test('should close the session after removing the registration', () async {
      await revoke(() => {}, completes);
    });
    test('should close the session after denial', () async {
      await revoke(
        () => throw json_rpc_2.RpcException(
          -32003,
          'Unauthorized',
          data: {'reason': 'unauthorized', 'details': 'Revoked'},
        ),
        throwsA(isA<ChatUnauthorizedException>()),
      );
    });
  });

  group('Conversation emoji over Noise', () {
    test('should sync chats with set, null and omitted emoji', () async {
      const timestamps = {'created_at_ms': 1000, 'updated_at_ms': 2000};
      final gateway = await connectChat((peer) {
        peer.registerMethod(
          rpcMethodSync,
          (json_rpc_2.Parameters _) => const {
            'conversations': [
              {'conversation_id': 'trip', 'emoji': '🇵🇹', ...timestamps},
              {'conversation_id': 'new', 'emoji': null, ...timestamps},
              {'conversation_id': 'no-emoji', ...timestamps},
            ],
            'prompts': <Object>[],
            ...emptySyncMetadata,
            'inbox': <Object>[],
          },
        );
      });
      ChatConversationSummary summary(String id, {String? emoji}) =>
          ChatConversationSummary(
            conversationId: id,
            emoji: emoji,
            createdAt: DateTime.utc(1970, 1, 1, 0, 0, 1),
            updatedAt: DateTime.utc(1970, 1, 1, 0, 0, 2),
          );

      final snapshot = await gateway.client.sync();

      expect(snapshot.conversations, [
        summary('trip', emoji: '🇵🇹'),
        summary('new'),
        summary('no-emoji'),
      ]);
    });

    test('should deliver an emoji without a title or activity time', () async {
      final gateway = await connectChat((_) {});
      final event = gateway.client.events.first;
      gateway.peer.sendNotification(rpcEventConversation, {
        'conversation_id': 'cook',
        'action': 'updated',
        'timestamp_ms': 3000,
        'emoji': '👩🏽‍🍳',
      });
      expect(
        await event,
        ChatConversationEvent(
          conversationId: 'cook',
          action: ChatConversationAction.updated,
          timestamp: DateTime.utc(1970, 1, 1, 0, 0, 3),
          emoji: '👩🏽‍🍳',
        ),
      );
    });
  });

  group('Live over Noise', () {
    final offer = 'v=0\r\n${'a=candidate:1 1 udp 1 192.0.2.7 9\r\n' * 1500}';
    final answer = 'v=0\r\n${'a=candidate:2 1 udp 1 192.0.2.8 9\r\n' * 3000}';

    Future<ApolloRpcClient> connect(
      void Function(json_rpc_2.Peer peer) registerHandlers,
    ) async {
      final keyPair = await generateX25519KeyPair();
      final (clientTransport, serverTransport) = makeChannelPair();
      final server = startFakeNoiseRpcServer(
        transport: serverTransport,
        responderPrivateKey: keyPair.privateKey,
        psk: Uint8List(32),
        registerHandlers: (peer) {
          peer.registerMethod('hello', helloReply);
          registerHandlers(peer);
        },
      );
      final connected =
          await connectionServiceOver(_FakeConnector(clientTransport))
              .connectAndNegotiate(
                target: RelayConnectionTarget.device(
                  relayUri: Uri.parse('wss://relay.example.com'),
                  mailboxId: 'mbx-live',
                  deviceId: 'dev-1',
                ),
                psk: Uint8List(32),
                remoteStaticPublicKey: keyPair.publicKey,
              );
      addTearDown(() async {
        await connected.close();
        await (await server).done;
      });
      return connected.client;
    }

    test('should exchange large connection descriptions', () async {
      final requests = <Object?>[];
      final client = await connect((peer) {
        peer.registerMethod('start_live', (json_rpc_2.Parameters params) {
          requests.add(params.value);
          return {'call_id': 'call-1', 'answer_sdp': answer};
        });
      });

      final call = await client.startLive(
        conversationId: 'trip',
        offerSdp: offer,
        voice: 'marin',
        language: 'pt-PT',
        timeZone: 'Europe/Lisbon',
        agentName: 'Señor Bot',
      );
      await client.startLive(conversationId: 'trip', offerSdp: offer);

      expect(call, StartedLiveCall(callId: 'call-1', answerSdp: answer));
      expect(requests, [
        {
          'conversation_id': 'trip',
          'offer_sdp': offer,
          'voice': 'marin',
          'language': 'pt-PT',
          'time_zone': 'Europe/Lisbon',
          'agent_name': 'Señor Bot',
        },
        {'conversation_id': 'trip', 'offer_sdp': offer},
      ]);
    });

    test('should ask whether the user heard a result', () async {
      final requests = <Object?>[];
      final client = await connect((peer) {
        peer.registerMethod('check_telling', (json_rpc_2.Parameters params) {
          requests.add(params.value);
          return {'is_told': requests.length == 1};
        });
      });
      const cutOff = (isUser: false, text: 'It leaves at—', isCutOff: true);
      const user = (isUser: true, text: 'Hold on 🚆', isCutOff: false);

      final verdicts = [
        for (final isSummary in [false, true])
          await client.checkTelling(
            'The train leaves at 9:39.',
            isSummary: isSummary,
            said: [cutOff, user],
          ),
      ];

      expect(verdicts, [true, false]);
      const request = {
        'text': 'The train leaves at 9:39.',
        'said': [
          {'speaker': 'voice', 'text': 'It leaves at—', 'cut_off': true},
          {'speaker': 'user', 'text': 'Hold on 🚆'},
        ],
      };
      expect(requests, [
        request,
        {...request, 'is_summary': true},
      ]);
    });

    test('should send a large picture and read what is on it', () async {
      final jpeg = Uint8List(maxScreenCaptureBytes)..fillRange(0, 9, 0xff);
      final requests = <Object?>[];
      final client = await connect((peer) {
        peer.registerMethod('look_at_screen', (json_rpc_2.Parameters params) {
          requests.add(params.value);
          return params.asMap.containsKey('question')
              ? const <String, Object>{}
              : {'text': 'Settings ⚙️'};
        });
      });

      expect(await client.lookAtScreen(jpeg), 'Settings ⚙️');
      expect(
        await client.lookAtScreen(
          jpeg,
          question: 'Call her.',
          agentName: 'Señor Bot',
        ),
        isNull,
      );
      expect(requests, [
        {'data': jpeg},
        {'data': jpeg, 'question': 'Call her.', 'agent_name': 'Señor Bot'},
      ]);
      await expectLater(
        client.lookAtScreen(Uint8List(maxScreenCaptureBytes + 1)),
        throwsA(isA<InvalidRpcParamsException>()),
      );
    });

    for (final isSignedIn in [true, false, null]) {
      test('should read a sign-in that is $isSignedIn', () async {
        final client = await connect((peer) {
          peer.registerMethod(
            'live_status',
            (json_rpc_2.Parameters _) => {
              'is_signed_in': isSignedIn,
              'voices': ['juniper', 'sol'],
              'default_voice': 'juniper',
            },
          );
        });

        final status = await client.liveStatus();

        expect(status.isSignedIn, isSignedIn);
        expect(status.voices, ['juniper', 'sol']);
        expect(status.defaultVoice, 'juniper');
      });
    }

    final resetsAt = DateTime.utc(2027, 1, 2, 3, 4, 5);
    for (final (reason, extra, matcher) in [
      (
        'live_not_signed_in',
        const <String, Object>{},
        isA<LiveNotSignedInRpcException>(),
      ),
      (
        'live_used_up',
        {
          'resets_at_ms': resetsAt.millisecondsSinceEpoch,
          'provider_message': 'Voice is back at 6 😴',
        },
        isA<LiveUsedUpRpcException>()
            .having((error) => error.resetsAt, 'resetsAt', resetsAt)
            .having(
              (error) => error.providerMessage,
              'providerMessage',
              'Voice is back at 6 😴',
            ),
      ),
      (
        'live_refused',
        const {'provider_message': 'Unknown voice'},
        isA<LiveRefusedRpcException>().having(
          (error) => error.providerMessage,
          'providerMessage',
          'Unknown voice',
        ),
      ),
      (
        'live_unavailable',
        const <String, Object>{},
        isA<LiveUnavailableRpcException>(),
      ),
      (
        'live_too_slow',
        const <String, Object>{},
        isA<LiveTooSlowRpcException>(),
      ),
    ]) {
      test('should tell the app that a call failed with $reason', () async {
        final client = await connect((peer) {
          peer.registerMethod('start_live', (json_rpc_2.Parameters _) {
            throw json_rpc_2.RpcException(
              -32010,
              'No call',
              data: {'reason': reason, 'details': 'Request failed', ...extra},
            );
          });
        });

        await expectLater(
          client.startLive(conversationId: 'trip', offerSdp: offer),
          throwsA(matcher),
        );
      });
    }

    test('should mark only the messages that come from Live', () async {
      final sent = <Object?>[];
      final client = await connect((peer) {
        peer.registerMethod('send', (json_rpc_2.Parameters params) {
          sent.add(params.value);
          return {
            'conversation_id': 'trip',
            'client_message_id': params['client_message_id'].asString,
            'deduplicated': false,
          };
        });
      });

      await client.send(
        conversationId: 'trip',
        clientMessageId: 'spoken',
        text: 'Also book a table 🍽',
        fromLive: true,
        callContext: const [
          (isUser: true, text: 'A table'),
          (isUser: false, text: 'For how many?'),
        ],
      );
      await client.send(
        conversationId: 'trip',
        clientMessageId: 'typed',
        text: 'Thanks',
      );

      expect(sent, [
        {
          'conversation_id': 'trip',
          'client_message_id': 'spoken',
          'text': 'Also book a table 🍽',
          'from_live': true,
          'call_context': [
            {'speaker': 'user', 'text': 'A table'},
            {'speaker': 'voice', 'text': 'For how many?'},
          ],
        },
        {
          'conversation_id': 'trip',
          'client_message_id': 'typed',
          'text': 'Thanks',
        },
      ]);
    });
  });

  group('Inbox over Noise', () {
    const card = {
      'card_id': 42,
      'title': 'Forecast',
      'content': 'Rain tomorrow',
      'created_at_ms': 1700000000123,
      'is_read': true,
      'conversation_id': 'conv-42',
    };
    final expected = InboxCard(
      cardId: 42,
      title: 'Forecast',
      content: 'Rain tomorrow',
      createdAt: DateTime.utc(2023, 11, 14, 22, 13, 20, 123),
      isRead: true,
      conversationId: 'conv-42',
    );

    test(
      'should join report fragments before exposing the new revision',
      () async {
        final gateway = await connectChat((peer) {
          peer.registerMethod(rpcMethodSync, (json_rpc_2.Parameters params) {
            final args = params.asMap;
            return {
              ...emptySyncMetadata,
              'conversations': <Object>[],
              'prompts': <Object>[],
              if (args['continuation'] == null) ...{
                'inbox': <Object>[],
                'inbox_prefix': 'Rain ',
                'continuation': 1,
              } else ...{
                'inbox': [
                  {...card, 'content': 'tomorrow'},
                ],
                'inbox_revision': 42,
              },
            };
          });
        });
        final page = await gateway.client.sync();
        expect(page.inbox, [expected]);
        expect(page.inboxRevision, 42);
      },
    );

    test('should sync read cards with their linked conversation', () async {
      final gateway = await connectChat((peer) {
        peer.registerMethod(
          'sync',
          (json_rpc_2.Parameters _) => const {
            'conversations': <Object?>[],
            'prompts': <Object?>[],
            ...emptySyncMetadata,
            'inbox': [card],
          },
        );
      });
      expect((await gateway.client.sync()).inbox, [expected]);
    });

    test(
      'should skip malformed notifications and deliver inbox cards',
      () async {
        final gateway = await connectChat((_) {});
        final event = gateway.client.events.first;
        gateway.peer
          ..sendNotification('inbox', {'card_id': 1})
          ..sendNotification('inbox', card);
        expect(await event, ChatInboxEvent(card: expected));
      },
    );

    test('should acknowledge a delivery by its opaque event ID', () async {
      final calls = <Object?>[];
      final gateway = await connectChat((peer) {
        peer.registerMethod('ack', (json_rpc_2.Parameters params) {
          calls.add(params.asMap);
          return {'ok': true};
        });
      });
      final events = gateway.client.events.take(2).toList();
      gateway.peer
        ..sendNotification('inbox', card)
        ..sendNotification('inbox', {...card, 'event_id': 'evt:/雨+7'});
      final received = await events;
      expect(received, [
        ChatInboxEvent(card: expected),
        ChatInboxEvent(card: expected, eventId: 'evt:/雨+7'),
      ]);
      expect(received.first, isNot(received.last));
      await gateway.client.acknowledge(eventId: received.last.eventId!);
      expect(calls, [
        {'event_id': 'evt:/雨+7'},
      ]);
    });

    test(
      'should send the requested read boundary even if already ahead',
      () async {
        final calls = <Object?>[];
        final gateway = await connectChat((peer) {
          peer.registerMethod('read_conversation', (
            json_rpc_2.Parameters params,
          ) {
            calls.add(params.asMap);
            return {'conversation_id': 'trip', 'through_id': 57};
          });
        });
        await gateway.client.readConversation(
          conversationId: 'trip',
          throughId: 42,
        );
        expect(calls, [
          {'conversation_id': 'trip', 'through_id': 42},
        ]);
      },
    );

    test('should skip invalid reads and forward the next valid read', () async {
      final gateway = await connectChat((_) {});
      final event = gateway.client.events.first;
      gateway.peer
        ..sendNotification('conversation_read', {'conversation_id': 'trip'})
        ..sendNotification('conversation_read', {
          'conversation_id': '',
          'through_id': 5,
        })
        ..sendNotification('conversation_read', {
          'conversation_id': 'trip',
          'through_id': -1,
        })
        ..sendNotification('conversation_read', {
          'conversation_id': 'trip',
          'through_id': 42,
        });
      expect(
        await event,
        const ChatConversationReadEvent(conversationId: 'trip', throughId: 42),
      );
    });

    test('should preserve partial and missing read positions', () async {
      final gateway = await connectChat((peer) {
        peer.registerMethod(
          'sync',
          (json_rpc_2.Parameters _) => {
            'conversations': [
              {
                'conversation_id': 'trip',
                'latest_message_id': 57,
                'last_read_message_id': 42,
                'created_at_ms': 1000,
                'updated_at_ms': 2000,
              },
              {
                'conversation_id': 'unread',
                'latest_message_id': 11,
                'created_at_ms': 1000,
                'updated_at_ms': 2000,
              },
            ],
            'prompts': <Object>[],
            ...emptySyncMetadata,
            'inbox': <Object>[],
          },
        );
      });
      final snapshot = await gateway.client.sync();
      expect(
        snapshot.conversations.map(
          (item) => (
            item.conversationId,
            item.latestMessageId,
            item.lastReadMessageId,
          ),
        ),
        [('trip', 57, 42), ('unread', 11, null)],
      );
    });

    test('should acknowledge only through the requested card', () async {
      final calls = <Object?>[];
      final gateway = await connectChat((peer) {
        peer.registerMethod('read_inbox', (json_rpc_2.Parameters params) {
          calls.add(params.asMap);
          return {'through_id': 42};
        });
      });
      await gateway.client.readInbox(throughId: 42);
      expect(calls, [
        {'through_id': 42},
      ]);
    });

    for (final reason in ['invalid_params', 'not_found', 'conflict']) {
      test('should reject a card reply when send returns $reason', () async {
        final calls = <Object?>[];
        final gateway = await connectChat((peer) {
          peer.registerMethod('send', (json_rpc_2.Parameters params) {
            calls.add(params.asMap);
            throw json_rpc_2.RpcException(
              -32006,
              'Rejected',
              data: {'reason': reason, 'details': 'Cannot reply to this card'},
            );
          });
        });
        await expectLater(
          gateway.client.sendMessage(
            conversationId: 'conv-42',
            clientMessageId: 'msg-7',
            text: 'When?',
            inboxCardId: 42,
          ),
          throwsA(isA<ChatSendRejectedException>()),
        );
        expect(calls, [
          {
            'conversation_id': 'conv-42',
            'client_message_id': 'msg-7',
            'text': 'When?',
            'inbox_card_id': 42,
          },
        ]);
      });
    }
  });

  group('Event acknowledgements over Noise', () {
    test('should preserve delivery IDs only on eligible events', () async {
      final gateway = await connectChat((_) {});
      final events = gateway.client.events.take(4).toList();
      const common = {
        'conversation_id': 'conv-1',
        'timestamp_ms': 1700000005000,
      };
      gateway.peer
        ..sendNotification('delta', {
          ...common,
          'delta': 'Reply',
          'reset': false,
          'event_id': 'ignored',
        })
        ..sendNotification('message', {
          ...common,
          'role': 'assistant',
          'content': 'Reply',
          'message_id': 2,
          'event_id': 'message-7',
        })
        ..sendNotification('turn', {
          ...common,
          'status': 'finished',
          'event_id': 'turn-8',
        })
        ..sendNotification('prompt', {
          ...common,
          'prompt_id': 'approval:req-1',
          'kind': 'approval',
          'event_id': 'prompt-9',
          'approval': {
            'command': 'ls',
            'reason': 'List files',
            'actions': [
              {'label': 'Allow Once', 'choice': 'once', 'style': 'primary'},
              {'label': 'Deny', 'choice': 'deny', 'style': 'danger'},
            ],
            'smart_denied': false,
            'timeout_seconds': 300,
          },
        });
      expect((await events).map((event) => event.eventId), [
        null,
        'message-7',
        'turn-8',
        'prompt-9',
      ]);
    });

    for (final (reason, ok) in [('negative', false), ('malformed', 'true')]) {
      test('should fail on a $reason acknowledgement', () async {
        final gateway = await connectChat((peer) {
          peer.registerMethod('ack', (json_rpc_2.Parameters _) => {'ok': ok});
        });
        await expectLater(
          gateway.client.acknowledge(eventId: 'evt-1'),
          throwsA(isA<ChatGatewayUnavailableException>()),
        );
      });
    }
  });

  group('GatewayConnectionService and JsonRpcClientAdapter', () {
    test(
      'should negotiate hello and exchange pair and server events over Noise',
      () async {
        final keyPair = await generateX25519KeyPair();
        final psk = Uint8List.fromList(List<int>.filled(32, 0x42));
        final (clientTransport, serverTransport) = makeChannelPair();
        final connector = _FakeConnector(clientTransport);

        final serverFuture = startFakeNoiseRpcServer(
          transport: serverTransport,
          responderPrivateKey: keyPair.privateKey,
          psk: psk,
          registerHandlers: (peer) {
            peer
              ..registerMethod(rpcMethodHello, (json_rpc_2.Parameters params) {
                final version = params['protocol_version'].asInt;
                return {
                  'protocol_version': version,
                  'plugin_version': '0.1.0',
                  'min_protocol_version': 1,
                  'max_protocol_version': apolloProtocolVersion,
                };
              })
              ..registerMethod(rpcMethodPair, (json_rpc_2.Parameters params) {
                final name = params['device_name'].asString;
                expect(name, equals('Jeph’s iPhone 🚀'));
                return {
                  'device_id': 'dev-999',
                  'device_secret': 'sec-xyz',
                  'preview_key': 'prev-xyz',
                };
              });
          },
        );

        final service = connectionServiceOver(connector);

        final connected = await service.connectAndNegotiate(
          target: RelayConnectionTarget.device(
            relayUri: Uri.parse('https://relay.example.com'),
            mailboxId: 'mbx-abc',
            deviceId: 'dev-1',
          ),
          psk: psk,
          remoteStaticPublicKey: keyPair.publicKey,
        );
        final server = await serverFuture;

        expect(
          connector.connectedUri,
          equals(
            Uri.parse('wss://relay.example.com/v2/app/mbx-abc?device_id=dev-1'),
          ),
        );
        expect(
          connected.helloInfo,
          equals(
            const HelloInfo(
              protocolVersion: apolloProtocolVersion,
              pluginVersion: '0.1.0',
              minProtocolVersion: 1,
              maxProtocolVersion: apolloProtocolVersion,
            ),
          ),
        );

        final credentials = await connected.client.pair(
          deviceName: 'Jeph’s iPhone 🚀',
        );
        expect(
          credentials,
          equals(
            const PairCredentials(
              deviceId: 'dev-999',
              deviceSecret: 'sec-xyz',
              previewKey: 'prev-xyz',
            ),
          ),
        );

        final largeText = '🚀 Apollo chunked event — 日本語 & café\n' * 3000;
        expect(
          utf8.encode(largeText).length,
          greaterThan(noiseMaxMessageBytes),
        );
        final eventFuture = connected.client.events.first;
        server.peer.sendNotification('future_unknown_event', {
          'text': largeText,
        });
        final receivedEvent = await eventFuture;
        expect(receivedEvent, isA<UnknownServerEvent>());
        final unknownEvent = receivedEvent as UnknownServerEvent;
        expect(unknownEvent.method, equals('future_unknown_event'));
        expect(unknownEvent.params['text'], equals(largeText));

        await connected.close();
        await server.done;
      },
    );

    test('should call send RPC and stream typed turn and message events while '
        'dropping malformed events over Noise', () async {
      final keyPair = await generateX25519KeyPair();
      final psk = Uint8List.fromList(List<int>.filled(32, 0x33));
      final (clientTransport, serverTransport) = makeChannelPair();

      final serverFuture = startFakeNoiseRpcServer(
        transport: serverTransport,
        responderPrivateKey: keyPair.privateKey,
        psk: psk,
        registerHandlers: (peer) {
          peer
            ..registerMethod(rpcMethodHello, (json_rpc_2.Parameters _) {
              return {
                'protocol_version': apolloProtocolVersion,
                'plugin_version': '0.1.0',
                'min_protocol_version': 1,
                'max_protocol_version': apolloProtocolVersion,
              };
            })
            ..registerMethod(rpcMethodSend, (json_rpc_2.Parameters params) {
              expect(params['conversation_id'].asString, equals('conv-alpha'));
              expect(params['client_message_id'].asString, equals('msg-1'));
              expect(params['text'].asString, equals('Hello Hermes! 🚀'));
              expect(params.asMap, isNot(contains('inbox_card_id')));
              expect(params.asMap, isNot(contains('attachments')));
              return {
                'conversation_id': 'conv-alpha',
                'client_message_id': 'msg-1',
                'deduplicated': false,
              };
            })
            ..registerMethod(rpcMethodStop, (json_rpc_2.Parameters params) {
              expect(params['conversation_id'].asString, equals('conv-alpha'));
              return {'conversation_id': 'conv-alpha', 'stopped': true};
            });
        },
      );

      final service = connectionServiceOver(_FakeConnector(clientTransport));

      final connected = await service.connectAndNegotiate(
        target: RelayConnectionTarget.device(
          relayUri: Uri.parse('ws://127.0.0.1:8080'),
          mailboxId: 'mbx-abc',
          deviceId: 'dev-1',
        ),
        psk: psk,
        remoteStaticPublicKey: keyPair.publicKey,
      );
      final server = await serverFuture;

      final receipt = await connected.client.send(
        conversationId: 'conv-alpha',
        clientMessageId: 'msg-1',
        text: 'Hello Hermes! 🚀',
      );
      expect(
        receipt,
        equals(
          const SendReceipt(
            conversationId: 'conv-alpha',
            clientMessageId: 'msg-1',
            deduplicated: false,
          ),
        ),
      );

      final stopReceipt = await connected.client.stop(
        conversationId: 'conv-alpha',
      );
      expect(
        stopReceipt,
        equals(const StopReceipt(conversationId: 'conv-alpha', stopped: true)),
      );

      final collectedEventsFuture = connected.client.events.take(4).toList();
      server.peer
        ..sendNotification(rpcEventTurn, {
          'conversation_id': 'conv-alpha',
          'status': 'started',
          'timestamp_ms': 1700000000000,
          'client_message_id': 'msg-1',
          'error': null,
        })
        ..sendNotification(rpcEventTurn, {
          'conversation_id': 'conv-alpha',
          'status': 'future_unrecognized_status',
          'timestamp_ms': 1700000000500,
          'client_message_id': 'msg-1',
          'error': null,
        })
        ..sendNotification(rpcEventDelta, {
          'conversation_id': 'conv-alpha',
          'delta': 'Reply ',
          'timestamp_ms': 1700000000700,
          'reset': false,
        })
        ..sendNotification(rpcEventDelta, {
          'conversation_id': 'conv-alpha',
          'delta': 42,
          'timestamp_ms': 1700000000800,
          'reset': false,
        })
        ..sendNotification(rpcEventDelta, {
          'conversation_id': 'conv-alpha',
          'delta': 'Reply 日本語',
          'timestamp_ms': 1700000000900,
          'reset': true,
        })
        ..sendNotification(rpcEventMessage, {
          'conversation_id': 'conv-alpha',
          'role': 'assistant',
          'content': 'Reply 日本語',
          'timestamp_ms': 1700000001000,
          'activity': {
            'steps': [
              {
                'step_id': 'lookup',
                'kind': 'tool',
                'status': 'completed',
                'timestamp_ms': 1700000000400,
                'tool_name': 'search',
              },
            ],
          },
          'message_id': 2,
          'client_message_id': null,
        });

      final events = await collectedEventsFuture;
      expect(
        events,
        equals(const [
          TurnServerEvent(
            conversationId: 'conv-alpha',
            status: RpcTurnStatus.started,
            timestampMs: 1700000000000,
            clientMessageId: 'msg-1',
          ),
          DeltaServerEvent(
            conversationId: 'conv-alpha',
            delta: 'Reply ',
            timestampMs: 1700000000700,
          ),
          DeltaServerEvent(
            conversationId: 'conv-alpha',
            delta: 'Reply 日本語',
            timestampMs: 1700000000900,
            reset: true,
          ),
          MessageServerEvent(
            conversationId: 'conv-alpha',
            role: RpcMessageRole.assistant,
            content: 'Reply 日本語',
            timestampMs: 1700000001000,
            steps: [
              RpcActivityStep(
                stepId: 'lookup',
                kind: RpcStepKind.tool,
                status: RpcStepStatus.completed,
                timestampMs: 1700000000400,
                toolName: 'search',
              ),
            ],
            messageId: 2,
          ),
        ]),
      );

      await connected.close();
      await server.done;
    });

    test('should buffer catch-up events sent immediately after hello until the '
        'first events listener attaches', () async {
      final keyPair = await generateX25519KeyPair();
      final psk = Uint8List.fromList(List<int>.filled(32, 0x44));
      final (clientTransport, serverTransport) = makeChannelPair();

      final serverFuture = startFakeNoiseRpcServer(
        transport: serverTransport,
        responderPrivateKey: keyPair.privateKey,
        psk: psk,
        registerHandlers: (peer) {
          peer.registerMethod(rpcMethodHello, (json_rpc_2.Parameters _) {
            Timer.run(() {
              peer
                ..sendNotification(rpcEventTurn, {
                  'conversation_id': 'conv-catchup',
                  'status': 'started',
                  'timestamp_ms': 1700000000000,
                  'client_message_id': 'msg-1',
                  'error': null,
                })
                ..sendNotification(rpcEventDelta, {
                  'conversation_id': 'conv-catchup',
                  'delta': 'Buffered reply so far',
                  'timestamp_ms': 1700000000100,
                  'reset': true,
                });
            });
            return {
              'protocol_version': apolloProtocolVersion,
              'plugin_version': '0.1.0',
              'min_protocol_version': 1,
              'max_protocol_version': apolloProtocolVersion,
            };
          });
        },
      );

      final service = connectionServiceOver(_FakeConnector(clientTransport));

      final connected = await service.connectAndNegotiate(
        target: RelayConnectionTarget.device(
          relayUri: Uri.parse('ws://127.0.0.1:8080'),
          mailboxId: 'mbx-abc',
          deviceId: 'dev-1',
        ),
        psk: psk,
        remoteStaticPublicKey: keyPair.publicKey,
      );
      final server = await serverFuture;

      await Future<void>.delayed(const Duration(milliseconds: 20));
      final eventsFuture = connected.client.events.take(3).toList();
      server.peer.sendNotification(rpcEventDelta, {
        'conversation_id': 'conv-catchup',
        'delta': ' + live tail',
        'timestamp_ms': 1700000000200,
        'reset': false,
      });

      final events = await eventsFuture;
      expect(
        events,
        equals(const [
          TurnServerEvent(
            conversationId: 'conv-catchup',
            status: RpcTurnStatus.started,
            timestampMs: 1700000000000,
            clientMessageId: 'msg-1',
          ),
          DeltaServerEvent(
            conversationId: 'conv-catchup',
            delta: 'Buffered reply so far',
            timestampMs: 1700000000100,
            reset: true,
          ),
          DeltaServerEvent(
            conversationId: 'conv-catchup',
            delta: ' + live tail',
            timestampMs: 1700000000200,
          ),
        ]),
      );

      await connected.close();
      await server.done;
    });

    test('should throw UnsupportedProtocolVersionException and close transport '
        'when plugin rejects hello version', () async {
      final keyPair = await generateX25519KeyPair();
      final psk = Uint8List.fromList(List<int>.filled(32, 0x55));
      final (clientTransport, serverTransport) = makeChannelPair();

      final serverFuture = startFakeNoiseRpcServer(
        transport: serverTransport,
        responderPrivateKey: keyPair.privateKey,
        psk: psk,
        registerHandlers: (peer) {
          peer.registerMethod(rpcMethodHello, (json_rpc_2.Parameters _) {
            throw json_rpc_2.RpcException(
              -32001,
              'Unsupported protocol version',
              data: {
                'reason': 'unsupported_protocol_version',
                'details': 'protocol version 99 is not supported',
                'min_protocol_version': 1,
                'max_protocol_version': 2,
              },
            );
          });
        },
      );

      final service = connectionServiceOver(_FakeConnector(clientTransport));

      await expectLater(
        service.connectAndNegotiate(
          target: RelayConnectionTarget.device(
            relayUri: Uri.parse('ws://127.0.0.1:8080'),
            mailboxId: 'mbx-abc',
            deviceId: 'dev-1',
          ),
          psk: psk,
          remoteStaticPublicKey: keyPair.publicKey,
          protocolVersion: 99,
        ),
        throwsA(
          isA<UnsupportedProtocolVersionException>()
              .having((e) => e.minProtocolVersion, 'minProtocolVersion', 1)
              .having((e) => e.maxProtocolVersion, 'maxProtocolVersion', 2),
        ),
      );

      final server = await serverFuture;
      await server.done;
      expect(clientTransport.closed, isTrue);
    });

    for (final (reason, reply) in [
      ('empty', ''),
      ('not JSON', '{'),
      ('not an object', '[]'),
      ('without a result or an error', '{"id":0}'),
      ('with a malformed result', '{"id":0,"result":{"protocol_version":"x"}}'),
    ]) {
      test('should refuse a hello reply that is $reason', () {
        expect(
          () => decodeHello(utf8.encode(reply)),
          throwsA(isA<RpcTransportException>()),
        );
      });
    }

    test('should exchange sync, rename, delete, conversation events, and map '
        'not_found and conflict errors over Noise', () async {
      final keyPair = await generateX25519KeyPair();
      final psk = Uint8List.fromList(List<int>.filled(32, 0x61));
      final (clientTransport, serverTransport) = makeChannelPair();

      final serverFuture = startFakeNoiseRpcServer(
        transport: serverTransport,
        responderPrivateKey: keyPair.privateKey,
        psk: psk,
        registerHandlers: (peer) {
          peer
            ..registerMethod(rpcMethodHello, (json_rpc_2.Parameters _) {
              return {
                'protocol_version': apolloProtocolVersion,
                'plugin_version': '0.1.0',
                'min_protocol_version': 1,
                'max_protocol_version': apolloProtocolVersion,
              };
            })
            ..registerMethod(rpcMethodSync, (json_rpc_2.Parameters _) {
              return {
                'conversations': [
                  {
                    'conversation_id': 'conv-1',
                    'title': 'Lisbon in March 🇵🇹',
                    'title_source': 'llm',
                    'latest_message_id': 7,
                    'latest_message_preview': 'Take the tram to Belém.',
                    'created_at_ms': 1700000000000,
                    'updated_at_ms': 1700000500000,
                  },
                ],
                'prompts': <Object>[],
                ...emptySyncMetadata,
                'inbox': <Object>[],
              };
            })
            ..registerMethod(rpcMethodRename, (json_rpc_2.Parameters params) {
              final id = params['conversation_id'].asString;
              final title = params['title'].asString;
              if (id == 'missing') {
                throw json_rpc_2.RpcException(
                  -32005,
                  'Not found',
                  data: {
                    'reason': 'not_found',
                    'details': 'conversation not found',
                  },
                );
              }
              if (title == 'Duplicate') {
                throw json_rpc_2.RpcException(
                  -32006,
                  'Conflict',
                  data: {
                    'reason': 'conflict',
                    'details': 'title already in use',
                  },
                );
              }
              return {
                'conversation_id': id,
                'title': title,
                'title_source': 'user',
              };
            })
            ..registerMethod(rpcMethodDelete, (json_rpc_2.Parameters params) {
              final id = params['conversation_id'].asString;
              if (id == 'busy') {
                throw json_rpc_2.RpcException(
                  -32006,
                  'Conflict',
                  data: {
                    'reason': 'conflict',
                    'details': 'conversation is active',
                  },
                );
              }
              return {'conversation_id': id, 'deleted': true};
            });
        },
      );

      final service = connectionServiceOver(_FakeConnector(clientTransport));
      final connected = await service.connectAndNegotiate(
        target: RelayConnectionTarget.device(
          relayUri: Uri.parse('ws://127.0.0.1:8080'),
          mailboxId: 'mbx-sync',
          deviceId: 'dev-1',
        ),
        psk: psk,
        remoteStaticPublicKey: keyPair.publicKey,
      );
      final server = await serverFuture;

      final eventsFuture = connected.client.events.take(1).toList();
      server.peer.sendNotification(rpcEventConversation, {
        'conversation_id': 'conv-1',
        'action': 'updated',
        'title': 'Lisbon Trip 🇵🇹',
        'title_source': 'user',
        'latest_message_id': 8,
        'created_at_ms': 1700000000000,
        'updated_at_ms': 1700000600000,
        'timestamp_ms': 1700000600000,
      });

      final snapshot = await connected.client.sync();
      expect(
        snapshot,
        equals(
          SyncSnapshot(
            conversationCursor: 'epoch:1',
            conversations: const [
              RpcConversationSummary(
                conversationId: 'conv-1',
                title: 'Lisbon in March 🇵🇹',
                titleSource: RpcConversationTitleSource.llm,
                latestMessageId: 7,
                latestMessagePreview: 'Take the tram to Belém.',
                createdAtMs: 1700000000000,
                updatedAtMs: 1700000500000,
              ),
            ],
          ),
        ),
      );

      final renamed = await connected.client.rename(
        conversationId: 'conv-1',
        title: 'Lisbon Trip 🇵🇹',
      );
      expect(
        renamed,
        equals(
          const RenameReceipt(
            conversationId: 'conv-1',
            title: 'Lisbon Trip 🇵🇹',
            titleSource: RpcConversationTitleSource.user,
          ),
        ),
      );

      await expectLater(
        connected.client.rename(conversationId: 'missing', title: 'Anything'),
        throwsA(isA<NotFoundRpcException>()),
      );
      await expectLater(
        connected.client.rename(conversationId: 'conv-1', title: 'Duplicate'),
        throwsA(isA<ConflictRpcException>()),
      );

      final deleted = await connected.client.delete(conversationId: 'conv-1');
      expect(
        deleted,
        equals(const DeleteReceipt(conversationId: 'conv-1', deleted: true)),
      );
      await expectLater(
        connected.client.delete(conversationId: 'busy'),
        throwsA(isA<ConflictRpcException>()),
      );

      final events = await eventsFuture;
      expect(
        events,
        equals(const [
          ConversationServerEvent(
            conversationId: 'conv-1',
            action: RpcConversationAction.updated,
            title: 'Lisbon Trip 🇵🇹',
            titleSource: RpcConversationTitleSource.user,
            latestMessageId: 8,
            createdAtMs: 1700000000000,
            updatedAtMs: 1700000600000,
            timestampMs: 1700000600000,
          ),
        ]),
      );

      await connected.close();
      await server.done;
    });

    test('should exchange history delta, page, fingerprint unchanged, and '
        'not-found errors over Noise', () async {
      final keyPair = await generateX25519KeyPair();
      final psk = Uint8List.fromList(List<int>.filled(32, 0x44));
      final (clientTransport, serverTransport) = makeChannelPair();
      final connector = _FakeConnector(clientTransport);
      final observedRequests = <Map<String, Object?>>[];

      final serverFuture = startFakeNoiseRpcServer(
        transport: serverTransport,
        responderPrivateKey: keyPair.privateKey,
        psk: psk,
        registerHandlers: (peer) {
          peer
            ..registerMethod(rpcMethodHello, (json_rpc_2.Parameters params) {
              return {
                'protocol_version': apolloProtocolVersion,
                'plugin_version': '0.1.0',
                'min_protocol_version': 1,
                'max_protocol_version': apolloProtocolVersion,
              };
            })
            ..registerMethod(rpcMethodHistory, (json_rpc_2.Parameters params) {
              final raw = Map<String, Object?>.from(
                params.asMap.cast<String, Object?>(),
              );
              observedRequests.add(raw);
              final conversationId = raw['conversation_id'] as String?;
              if (conversationId == 'missing') {
                throw json_rpc_2.RpcException(
                  -32005,
                  'conversation not found',
                  data: const {
                    'reason': 'not_found',
                    'details': 'conversation not found',
                  },
                );
              }
              if (raw['fingerprint'] == 'v1:matching-fp') {
                return {
                  'conversation_id': conversationId,
                  'unchanged': true,
                  'has_more': true,
                  'fingerprint': 'v1:matching-fp',
                  'messages': const <Object?>[],
                };
              }
              return {
                'conversation_id': conversationId,
                'unchanged': false,
                'has_more': raw['after_id'] != null,
                'fingerprint': 'v1:fresh-fp',
                'messages': [
                  {
                    'message_id': 11,
                    'role': 'user',
                    'content': 'Delta hello 🇵🇹',
                    'timestamp_ms': 1700000011000,
                    'client_message_id': 'c-11',
                    'steps': const <Object?>[],
                  },
                  {
                    'message_id': 12,
                    'role': 'assistant',
                    'content': 'Delta reply ✨',
                    'timestamp_ms': 1700000012000,
                    'steps': const <Object?>[],
                  },
                ],
              };
            });
        },
      );

      final service = connectionServiceOver(connector);

      final connected = await service.connectAndNegotiate(
        target: RelayConnectionTarget.device(
          relayUri: Uri.parse('https://relay.example.com'),
          mailboxId: 'mbx-hist',
          deviceId: 'dev-hist',
        ),
        psk: psk,
        remoteStaticPublicKey: keyPair.publicKey,
      );
      final server = await serverFuture;

      final deltaPage = await connected.client.history(
        conversationId: 'conv-1',
        afterId: 10,
        limit: 25,
      );
      expect(
        deltaPage,
        equals(
          RpcHistoryPage(
            conversationId: 'conv-1',
            unchanged: false,
            hasMore: true,
            fingerprint: 'v1:fresh-fp',
            messages: [
              RpcHistoryMessage(
                messageId: 11,
                role: RpcMessageRole.user,
                content: 'Delta hello 🇵🇹',
                timestampMs: 1700000011000,
                clientMessageId: 'c-11',
              ),
              RpcHistoryMessage(
                messageId: 12,
                role: RpcMessageRole.assistant,
                content: 'Delta reply ✨',
                timestampMs: 1700000012000,
              ),
            ],
          ),
        ),
      );

      final unchangedPage = await connected.client.history(
        conversationId: 'conv-1',
        beforeId: 11,
        limit: 25,
        fingerprint: 'v1:matching-fp',
      );
      expect(
        unchangedPage,
        equals(
          RpcHistoryPage(
            conversationId: 'conv-1',
            unchanged: true,
            hasMore: true,
            fingerprint: 'v1:matching-fp',
            messages: const [],
          ),
        ),
      );

      await expectLater(
        connected.client.history(conversationId: 'missing'),
        throwsA(isA<NotFoundRpcException>()),
      );

      expect(
        observedRequests,
        equals([
          {
            'conversation_id': 'conv-1',
            'after_id': 10,
            'before_id': null,
            'limit': 25,
            'fingerprint': null,
          },
          {
            'conversation_id': 'conv-1',
            'after_id': null,
            'before_id': 11,
            'limit': 25,
            'fingerprint': 'v1:matching-fp',
          },
          {
            'conversation_id': 'missing',
            'after_id': null,
            'before_id': null,
            'limit': null,
            'fingerprint': null,
          },
        ]),
      );

      await connected.close();
      await server.done;
    });

    test('should exchange prompt events, sync active prompts, and serialize '
        'respond RPC cleanly', () async {
      final keyPair = await generateX25519KeyPair();
      final psk = Uint8List.fromList(List<int>.filled(32, 0x55));
      final (clientTransport, serverTransport) = makeChannelPair();
      final connector = _FakeConnector(clientTransport);
      final observedRespondCalls = <Map<String, Object?>>[];

      final serverFuture = startFakeNoiseRpcServer(
        transport: serverTransport,
        responderPrivateKey: keyPair.privateKey,
        psk: psk,
        registerHandlers: (peer) {
          peer
            ..registerMethod(rpcMethodHello, (json_rpc_2.Parameters params) {
              return {
                'protocol_version': apolloProtocolVersion,
                'plugin_version': '0.1.0',
                'min_protocol_version': 1,
                'max_protocol_version': apolloProtocolVersion,
              };
            })
            ..registerMethod(rpcMethodSync, (json_rpc_2.Parameters _) {
              return {
                'conversations': const <Object?>[],
                ...emptySyncMetadata,
                'inbox': const <Object?>[],
                'prompts': [
                  {
                    'prompt_id': 'clarify:q-sync',
                    'conversation_id': 'conv-1',
                    'kind': 'question',
                    'timestamp_ms': 1700000000000,
                    'question': {
                      'question': 'Which time should I book?',
                      'choices': [
                        {'label': '7:30 PM', 'recommended': true},
                        {'label': '7:45 PM', 'recommended': false},
                      ],
                      'multi_select': false,
                      'allow_free_text': true,
                      'allow_skip': true,
                    },
                    'approval': null,
                  },
                ],
              };
            })
            ..registerMethod(rpcMethodRespond, (json_rpc_2.Parameters params) {
              final payload = Map<String, Object?>.from(
                params.asMap.cast<String, Object?>(),
              );
              observedRespondCalls.add(payload);
              return {
                'prompt_id': payload['prompt_id'],
                'conversation_id': payload['conversation_id'],
                'accepted': true,
                'reason': payload['skip'] == true ? 'skipped' : 'answered',
              };
            });
        },
      );

      final service = connectionServiceOver(connector);
      final connected = await service.connectAndNegotiate(
        target: RelayConnectionTarget.device(
          relayUri: Uri.parse('https://relay.example.com'),
          mailboxId: 'mbx-prompts',
          deviceId: 'dev-1',
        ),
        psk: psk,
        remoteStaticPublicKey: keyPair.publicKey,
      );
      final server = await serverFuture;

      final synced = await connected.client.sync();
      expect(
        synced.prompts,
        equals([
          RpcActivePrompt(
            promptId: 'clarify:q-sync',
            conversationId: 'conv-1',
            kind: RpcPromptKind.question,
            timestampMs: 1700000000000,
            question: RpcQuestionPrompt(
              question: 'Which time should I book?',
              choices: const [
                RpcPromptChoice(label: '7:30 PM', recommended: true),
                RpcPromptChoice(label: '7:45 PM'),
              ],
            ),
          ),
        ]),
      );

      final singleReceipt = await connected.client.respond(
        promptId: 'clarify:q-sync',
        conversationId: 'conv-1',
        choice: '7:30 PM',
      );
      expect(
        singleReceipt,
        equals(
          const RespondReceipt(
            promptId: 'clarify:q-sync',
            conversationId: 'conv-1',
            accepted: true,
            reason: RpcPromptCloseReason.answered,
          ),
        ),
      );

      final multiReceipt = await connected.client.respond(
        promptId: 'clarify:q-multi',
        conversationId: 'conv-1',
        choices: const ['Calendar', 'Weather'],
      );
      expect(multiReceipt.reason, equals(RpcPromptCloseReason.answered));

      final skipReceipt = await connected.client.respond(
        promptId: 'clarify:q-skip',
        conversationId: 'conv-1',
        skip: true,
      );
      expect(skipReceipt.reason, equals(RpcPromptCloseReason.skipped));

      expect(
        observedRespondCalls,
        equals([
          {
            'prompt_id': 'clarify:q-sync',
            'conversation_id': 'conv-1',
            'choice': '7:30 PM',
            'choices': null,
            'provider': null,
            'text': null,
            'skip': false,
            'cancel': false,
          },
          {
            'prompt_id': 'clarify:q-multi',
            'conversation_id': 'conv-1',
            'choice': null,
            'choices': ['Calendar', 'Weather'],
            'provider': null,
            'text': null,
            'skip': false,
            'cancel': false,
          },
          {
            'prompt_id': 'clarify:q-skip',
            'conversation_id': 'conv-1',
            'choice': null,
            'choices': null,
            'provider': null,
            'text': null,
            'skip': true,
            'cancel': false,
          },
        ]),
      );

      final receivedEvents = <RpcServerEvent>[];
      final sub = connected.client.events.listen(receivedEvents.add);

      server.peer.sendNotification(rpcEventPrompt, {
        'prompt_id': 'approval:req-1',
        'conversation_id': 'conv-1',
        'kind': 'approval',
        'timestamp_ms': 1700000005000,
        'question': null,
        'approval': {
          'command': 'rm -rf /volume1/backups/2025-11-*',
          'reason': 'recursive delete',
          'actions': [
            {'label': 'Allow Once', 'choice': 'once', 'style': 'primary'},
            {'label': 'Deny', 'choice': 'deny', 'style': 'danger'},
          ],
          'smart_denied': false,
          'timeout_seconds': 300,
        },
      });
      server.peer.sendNotification(rpcEventPromptClosed, {
        'prompt_id': 'approval:req-1',
        'conversation_id': 'conv-1',
        'kind': 'approval',
        'reason': 'answered',
        'timestamp_ms': 1700000009000,
      });

      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        receivedEvents,
        equals([
          PromptServerEvent(
            prompt: RpcActivePrompt(
              promptId: 'approval:req-1',
              conversationId: 'conv-1',
              kind: RpcPromptKind.approval,
              timestampMs: 1700000005000,
              approval: RpcApprovalPrompt(
                command: 'rm -rf /volume1/backups/2025-11-*',
                reason: 'recursive delete',
                actions: const [
                  RpcApprovalAction(
                    label: 'Allow Once',
                    choice: 'once',
                    style: RpcPromptActionStyle.primary,
                  ),
                  RpcApprovalAction(
                    label: 'Deny',
                    choice: 'deny',
                    style: RpcPromptActionStyle.danger,
                  ),
                ],
                timeoutSeconds: 300,
              ),
            ),
          ),
          const PromptClosedServerEvent(
            promptId: 'approval:req-1',
            conversationId: 'conv-1',
            kind: RpcPromptKind.approval,
            reason: RpcPromptCloseReason.answered,
            timestampMs: 1700000009000,
          ),
        ]),
      );

      await sub.cancel();
      await connected.close();
      await server.done;
    });

    test('should fetch commands, send provider in respond, and decode '
        'menu prompt events', () async {
      final keyPair = await generateX25519KeyPair();
      final psk = Uint8List.fromList(List<int>.filled(32, 0x55));
      final (clientTransport, serverTransport) = makeChannelPair();
      final receivedRespondParams = <Map<String, dynamic>>[];

      final serverFuture = startFakeNoiseRpcServer(
        transport: serverTransport,
        responderPrivateKey: keyPair.privateKey,
        psk: psk,
        registerHandlers: (peer) {
          peer
            ..registerMethod(rpcMethodHello, (json_rpc_2.Parameters _) {
              return {
                'protocol_version': apolloProtocolVersion,
                'plugin_version': '0.1.0',
                'min_protocol_version': 1,
                'max_protocol_version': apolloProtocolVersion,
              };
            })
            ..registerMethod(rpcMethodCommands, (json_rpc_2.Parameters _) {
              return {
                'commands': [
                  {
                    'name': 'model',
                    'description': 'Switch model',
                    'aliases': <String>[],
                    'args_hint': '[model]',
                    'category': 'Configuration',
                    'subcommands': <String>[],
                  },
                  {
                    'name': 'reload',
                    'description': 'Reload MCP or skills',
                    'aliases': <String>[],
                    'args_hint': null,
                    'category': 'Configuration',
                    'subcommands': ['mcp', 'skills'],
                  },
                ],
              };
            })
            ..registerMethod(rpcMethodRespond, (json_rpc_2.Parameters params) {
              final map = Map<String, dynamic>.from(params.asMap);
              receivedRespondParams.add(map);
              return {
                'prompt_id': map['prompt_id'],
                'conversation_id': map['conversation_id'],
                'accepted': true,
                'reason': (map['cancel'] as bool) ? 'cancelled' : 'answered',
              };
            });
        },
      );

      final service = connectionServiceOver(_FakeConnector(clientTransport));

      final connected = await service.connectAndNegotiate(
        target: RelayConnectionTarget.device(
          relayUri: Uri.parse('ws://127.0.0.1:8080'),
          mailboxId: 'mbx-abc',
          deviceId: 'dev-1',
        ),
        psk: psk,
        remoteStaticPublicKey: keyPair.publicKey,
      );
      final server = await serverFuture;

      final commands = await connected.client.commands();
      expect(
        commands,
        equals([
          RpcSlashCommand(
            name: 'model',
            description: 'Switch model',
            argsHint: '[model]',
            category: 'Configuration',
          ),
          RpcSlashCommand(
            name: 'reload',
            description: 'Reload MCP or skills',
            category: 'Configuration',
            subcommands: const ['mcp', 'skills'],
          ),
        ]),
      );

      await connected.client.respond(
        promptId: 'model_picker:mp-1',
        conversationId: 'conv-1',
        provider: 'anthropic',
        choice: 'claude-opus-4.5',
      );
      expect(
        receivedRespondParams.single,
        equals({
          'prompt_id': 'model_picker:mp-1',
          'conversation_id': 'conv-1',
          'choice': 'claude-opus-4.5',
          'choices': null,
          'provider': 'anthropic',
          'text': null,
          'skip': false,
          'cancel': false,
        }),
      );

      final receivedEvents = <RpcServerEvent>[];
      final sub = connected.client.events.listen(receivedEvents.add);

      server.peer
        ..sendNotification(rpcEventPrompt, {
          'prompt_id': 'model_picker:mp-1',
          'conversation_id': 'conv-1',
          'kind': 'model_picker',
          'timestamp_ms': 1700000010000,
          'question': null,
          'approval': null,
          'model_picker': {
            'current_model': 'claude-sonnet-4.5',
            'current_provider': 'anthropic',
            'current_provider_name': 'Anthropic',
            'timeout_seconds': 120,
            'providers': [
              {
                'slug': 'anthropic',
                'name': 'Anthropic',
                'is_current': true,
                'total_models': 1,
                'plan_line': null,
                'models': [
                  {
                    'model_id': 'claude-sonnet-4.5',
                    'label': 'claude-sonnet-4.5',
                    'is_current': true,
                    'usage_badge': '1×',
                  },
                ],
              },
            ],
          },
          'choice_picker': null,
          'slash_confirm': null,
        })
        ..sendNotification(rpcEventPrompt, {
          'prompt_id': 'choice_picker:cp-1',
          'conversation_id': 'conv-1',
          'kind': 'choice_picker',
          'timestamp_ms': 1700000011000,
          'question': null,
          'approval': null,
          'model_picker': null,
          'choice_picker': {
            'title': 'Keep going on another model:',
            'subtitle': null,
            'allow_cancel': true,
            'is_offer': true,
            'timeout_seconds': 120,
            'choices': [
              {
                'value': 'claude-haiku-4.5',
                'label': 'Switch to claude-haiku-4.5 (cheaper)',
                'is_current': false,
              },
            ],
          },
          'slash_confirm': null,
        })
        ..sendNotification(rpcEventPrompt, {
          'prompt_id': 'slash_confirm:sc-1',
          'conversation_id': 'conv-1',
          'kind': 'slash_confirm',
          'timestamp_ms': 1700000012000,
          'question': null,
          'approval': null,
          'model_picker': null,
          'choice_picker': null,
          'slash_confirm': {
            'title': '/new',
            'message': 'Start fresh?',
            'timeout_seconds': 300,
            'actions': [
              {'label': 'Approve Once', 'choice': 'once', 'style': 'primary'},
              {'label': 'Cancel', 'choice': 'cancel', 'style': 'secondary'},
            ],
          },
        });

      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(receivedEvents.length, 3);
      expect(
        (receivedEvents[0] as PromptServerEvent).prompt.kind,
        RpcPromptKind.modelPicker,
      );
      expect(
        (receivedEvents[1] as PromptServerEvent).prompt.choicePicker?.isOffer,
        isTrue,
      );
      expect(
        (receivedEvents[2] as PromptServerEvent).prompt.slashConfirm?.title,
        '/new',
      );

      await sub.cancel();
      await connected.close();
      await server.done;
    });
  });
}
