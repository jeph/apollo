import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/chat_fakes.dart';
import '../../support/pairing_fakes.dart';

const _wifi = ChatNetwork(1);
const _mobile = ChatNetwork(2);
const _unavailable = ChatGatewayUnavailableException('Hermes offline (4404)');

final class _Connectivity implements ChatConnectivity {
  final events = StreamController<ChatNetwork>.broadcast(sync: true);
  ChatNetwork current = _wifi;
  Completer<ChatNetwork>? pending;

  @override
  Stream<ChatNetwork> get changes => events.stream;

  @override
  Future<ChatNetwork> check() => pending?.future ?? Future.syncValue(current);

  void report(ChatNetwork network) {
    current = network;
    events.add(network);
  }
}

ChatGatewayTarget _target() {
  final gateway = buildTestPairedGateway();
  return ChatGatewayTarget(
    relayUri: gateway.relayUri,
    mailboxId: gateway.mailboxId,
    deviceId: gateway.deviceId,
    deviceSecret: gateway.deviceSecret,
    pluginPublicKey: gateway.pluginPublicKey,
  );
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

Future<int> _attemptsInOneHour(TestChatStack stack) async {
  stack.gatewayClient.connectError = _unavailable;
  await stack.service.connect(_target());
  var remaining = const Duration(hours: 1);
  final scheduler = stack.delayScheduler;
  while (scheduler.pending.isNotEmpty) {
    final delay = scheduler.pending.single.delay;
    if (delay > remaining) break;
    expect(delay, greaterThan(Duration.zero));
    remaining -= delay;
    stack.clock.advance(delay);
    scheduler.fireNext();
    await _settle();
  }
  return stack.gatewayClient.connectedTargets.length;
}

void main() {
  group('Chat reconnection', () {
    late _Connectivity network;
    late TestChatStack stack;
    late FakeChatGatewayClient client;
    late ManualChatDelayScheduler scheduler;

    setUp(() {
      network = _Connectivity();
      stack = TestChatStack.create(connectivity: network);
      client = stack.gatewayClient;
      scheduler = stack.delayScheduler;
    });

    tearDown(() async {
      await stack.dispose();
      await network.events.close();
    });

    test('should make no attempts in an hour without a network', () async {
      network.current = ChatNetwork.offline;
      expect(await _attemptsInOneHour(stack), 0);
      expect(stack.service.connectionSnapshot.isRelayUnreachable, isTrue);
      expect(scheduler.pending, isEmpty);
    });

    test(
      'should retain foreground retries when connectivity is unknown',
      () async {
        network.current = ChatNetwork.unknown;
        expect(await _attemptsInOneHour(stack), 244);
        expect(
          stack.service.connectionSnapshot.unreachableReason,
          ChatUnreachableReason.hermes,
        );
      },
    );

    test(
      'should limit background attempts and recover immediately on resume',
      () async {
        stack.service.setForeground(active: false);
        expect(await _attemptsInOneHour(stack), 20);
        expect(scheduler.pending.single.delay, const Duration(minutes: 5));
        client.connectError = null;
        stack.service.setForeground(active: true);
        await _settle();
        expect(
          stack.service.connectionSnapshot,
          const ChatConnectionSnapshot.connected(),
        );
        expect(scheduler.pending, isEmpty);
      },
    );

    test(
      'should coalesce flapping and ignore stale timers and duplicate reports',
      () async {
        client.connectError = _unavailable;
        await stack.service.connect(_target());
        final backoff = scheduler.pending.single;
        network.report(ChatNetwork.offline);
        expect(scheduler.pending, isEmpty);
        network.report(_wifi);
        final firstRestore = scheduler.pending.single;
        network
          ..report(ChatNetwork.offline)
          ..report(_mobile)
          ..report(_mobile);
        backoff.callback();
        firstRestore.callback();
        expect(client.connectedTargets, hasLength(1));
        expect(
          scheduler.pending.single.delay,
          lessThan(const Duration(seconds: 1)),
        );
        client.connectError = null;
        scheduler.fireNext();
        await _settle();
        network
          ..report(_wifi)
          ..report(ChatNetwork.offline)
          ..report(_mobile);
        expect(client.connectedTargets, hasLength(2));
        expect(client.disconnectCount, 0);
        expect(scheduler.pending, isEmpty);
        expect(stack.service.connectionSnapshot.isConnected, isTrue);
      },
    );

    test(
      'should expedite handoffs but keep backoff on duplicate reports',
      () async {
        client.connectError = _unavailable;
        await stack.service.connect(_target());
        network.report(_mobile);
        expect(
          scheduler.pending.single.delay,
          lessThan(const Duration(seconds: 1)),
        );
        scheduler.fireNext();
        await _settle();
        network.report(_mobile);
        expect(scheduler.pending.single.delay, const Duration(seconds: 2));
      },
    );

    test('should say how far it has synced when it reconnects', () async {
      client.onSync = (revision, _, _, _) async => ChatSyncSnapshot(
        conversations: const [],
        conversationCursor: 'epoch:9',
        inboxRevision: revision + 3,
      );
      await stack.service.connect(_target());
      client.emitConnectionState(ChatGatewayConnectionState.disconnected);
      await _settle();
      scheduler.fireNext();
      await _settle();

      expect(client.helloSyncPositions, [
        (conversationCursor: null, inboxRevision: 0),
        (conversationCursor: 'epoch:9', inboxRevision: 3),
      ]);
    });

    test('should check the connection whenever the network changes', () async {
      await stack.service.connect(_target());
      final checks = <int>[];
      for (final next in [
        _wifi,
        _mobile,
        _mobile,
        ChatNetwork.offline,
        _wifi,
        ChatNetwork.unknown,
      ]) {
        network.report(next);
        checks.add(client.connectionChecks);
      }

      expect(checks, [0, 1, 1, 2, 3, 3]);
      expect(client.connectedTargets, hasLength(1));
      expect(stack.service.connectionSnapshot.isConnected, isTrue);
    });

    test('should have no connection to check while reconnecting', () async {
      client.connectError = _unavailable;
      await stack.service.connect(_target());

      network.report(_mobile);

      expect(client.connectionChecks, 0);
      expect(scheduler.pending, hasLength(1));
    });

    test('should recover from a missed network event on user retry', () async {
      network.current = ChatNetwork.offline;
      await stack.service.connect(_target());
      await stack.service.reconnectNow();
      expect(client.connectedTargets, isEmpty);
      network.current = _wifi;
      await stack.service.reconnectNow();
      expect(stack.service.connectionSnapshot.isConnected, isTrue);
      expect(client.connectedTargets, hasLength(1));
    });

    test('should ignore stale checks and retry if monitoring fails', () async {
      client.connectError = _unavailable;
      await stack.service.connect(_target());
      final check = network.pending = Completer<ChatNetwork>();
      final reconnect = stack.service.reconnectNow();
      network.report(ChatNetwork.offline);
      check.complete(_wifi);
      await reconnect;
      expect(client.connectedTargets, hasLength(1));
      expect(scheduler.pending, isEmpty);
      network.events.addError(Exception('monitor unavailable'));
      client.connectError = null;
      scheduler.fireNext();
      await _settle();
      expect(stack.service.connectionSnapshot.isConnected, isTrue);
    });

    test(
      'should retry once after a network handoff during a failed connection',
      () async {
        client.connectError = _unavailable;
        await stack.service.connect(_target());
        final pending = client.pendingConnect = Completer<void>();
        scheduler.fireNext();
        network
          ..report(ChatNetwork.offline)
          ..report(_mobile);
        stack.service
          ..setForeground(active: false)
          ..setForeground(active: true);
        await stack.service.reconnectNow();
        await stack.service.flushOutbox();
        expect(client.connectedTargets, hasLength(2));
        expect(scheduler.pending, isEmpty);
        pending.complete();
        await _settle();
        expect(
          scheduler.pending.single.delay,
          lessThan(const Duration(seconds: 1)),
        );
        client.connectError = null;
        scheduler.fireNext();
        await _settle();
        expect(client.connectedTargets, hasLength(3));
        expect(scheduler.pending, isEmpty);
      },
    );

    test(
      'should cancel automatic recovery and release monitoring on detach',
      () async {
        client.connectError = _unavailable;
        await stack.service.connect(_target());
        network.report(_mobile);
        final timer = scheduler.pending.single;
        await stack.service.disconnect();
        timer.callback();
        network.report(_wifi);
        expect(network.events.hasListener, isFalse);
        expect(scheduler.pending, isEmpty);
        expect(client.connectedTargets, hasLength(1));
      },
    );

    test('should ignore an attempt finishing after disposal', () async {
      client.connectError = _unavailable;
      await stack.service.connect(_target());
      final pending = client.pendingConnect = Completer<void>();
      scheduler.fireNext();
      await stack.service.dispose();
      pending.complete();
      await _settle();
      expect(network.events.hasListener, isFalse);
      expect(scheduler.pending, isEmpty);
      expect(
        stack.service.connectionSnapshot,
        const ChatConnectionSnapshot.initial(),
      );
    });

    test(
      'should keep unauthorized sessions stopped until a new attachment',
      () async {
        client.connectError = const ChatUnauthorizedException('revoked');
        await stack.service.connect(_target());
        network
          ..report(ChatNetwork.offline)
          ..report(_mobile);
        stack.service
          ..setForeground(active: false)
          ..setForeground(active: true);
        await stack.service.flushOutbox();
        expect(scheduler.pending, isEmpty);
        expect(client.connectedTargets, hasLength(1));
        expect(stack.service.connectionSnapshot.detail, 'revoked');
        client.connectError = null;
        await stack.service.connect(_target());
        expect(stack.service.connectionSnapshot.isConnected, isTrue);
      },
    );

    test('should name the versions of an incompatible Hermes until the next '
        'attachment', () async {
      const mismatch = ProtocolMismatch(
        appProtocolVersion: 5,
        pluginMinProtocolVersion: 7,
        pluginMaxProtocolVersion: 8,
      );
      client.connectError = const ChatVersionMismatchException(
        'too old',
        mismatch: mismatch,
      );
      await stack.service.connect(_target());
      expect(stack.service.versionMismatch, (
        deviceId: _target().deviceId,
        mismatch: mismatch,
      ));

      client.connectError = null;
      await stack.service.connect(_target());
      expect(stack.service.versionMismatch, isNull);
      expect(stack.service.connectionSnapshot.isConnected, isTrue);
    });

    for (final (name, reconnect) in [
      ('an automatic', () async => scheduler.fireNext()),
      ('a manual', () => stack.service.reconnectNow()),
    ]) {
      test('should forget an incompatible Hermes after $name reconnect and '
          'a later disconnect', () async {
        client.connectError = const ChatVersionMismatchException(
          'too old',
          mismatch: ProtocolMismatch(
            appProtocolVersion: 5,
            pluginMinProtocolVersion: 7,
            pluginMaxProtocolVersion: 8,
          ),
        );
        await stack.service.connect(_target());
        expect(stack.service.versionMismatch, isNotNull);

        client.connectError = null;
        await reconnect();
        await _settle();
        expect(stack.service.connectionSnapshot.isConnected, isTrue);

        client.emitConnectionState(ChatGatewayConnectionState.disconnected);
        await _settle();
        expect(stack.service.connectionSnapshot.isConnected, isFalse);
        expect(stack.service.versionMismatch, isNull);
      });
    }

    test(
      'should retry temporary send failures in order on the same connection',
      () async {
        client.sendError = const ChatGatewayUnavailableException('Busy');
        await stack.service.enqueueNewConversation('First');
        await stack.service.enqueueMessage(
          conversationId: 'conv-1',
          rawText: 'Second',
        );
        await stack.service.connect(_target());
        const first = RecordedChatSend(
          conversationId: 'conv-1',
          clientMessageId: 'msg-1',
          text: 'First',
        );
        expect(client.sentMessages, [first]);
        expect(scheduler.pending.single.delay, const Duration(seconds: 1));

        scheduler.fireNext();
        await stack.service.waitForOutboxFlush();
        expect(client.sentMessages, [first, first]);
        expect(scheduler.pending.single.delay, const Duration(seconds: 2));

        client.sendError = null;
        scheduler.fireNext();
        await stack.service.waitForOutboxFlush();
        expect(client.sentMessages, [
          first,
          first,
          first,
          const RecordedChatSend(
            conversationId: 'conv-1',
            clientMessageId: 'msg-2',
            text: 'Second',
          ),
        ]);
        expect(await stack.outbox.listNextPending(), isEmpty);
        expect(client.connectedTargets, hasLength(1));
        expect(scheduler.pending, isEmpty);
      },
    );

    group('Sending to several chats', () {
      final photo = OutgoingAttachment(
        name: 'photo.jpg',
        mimeType: 'image/jpeg',
        bytes: Uint8List(8),
      );
      late Map<String, Completer<void>> replies;

      List<String> sent() => [
        for (final message in client.sentMessages)
          '${message.conversationId}: ${message.text}',
      ];

      Future<void> write(
        String conversationId,
        String text, {
        bool hasPhoto = false,
      }) async {
        stack.clock.advance(const Duration(seconds: 1));
        await stack.service.enqueueMessage(
          conversationId: conversationId,
          rawText: text,
          attachments: [if (hasPhoto) photo],
        );
      }

      Future<void> connect() async {
        unawaited(stack.service.connect(_target()));
        await pumpEventQueue();
      }

      setUp(() {
        replies = {};
        client.onSendMessage = (request) async {
          await replies[request.text]?.future;
          return ChatSendReceipt(
            conversationId: request.conversationId,
            clientMessageId: request.clientMessageId,
            deduplicated: false,
          );
        };
      });

      test('should pass an upload in another chat but keep each chat in '
          'order', () async {
        final upload = replies['Photo'] = Completer<void>();
        await write('trip', 'Photo', hasPhoto: true);
        await write('trip', 'What is this?');
        await write('work', 'Hello');
        await write('work', 'Anyone there?');

        await connect();
        expect(sent(), ['trip: Photo', 'work: Hello', 'work: Anyone there?']);

        upload.complete();
        await stack.service.waitForOutboxFlush();
        expect(sent().last, 'trip: What is this?');
        expect(client.sentMessages, hasLength(4));
      });

      test('should send a message written during an upload in another '
          'chat', () async {
        final upload = replies['Photo'] = Completer<void>();
        await write('trip', 'Photo', hasPhoto: true);
        await connect();

        await write('trip', 'What is this?');
        await write('work', 'Hello');
        unawaited(stack.service.flushOutbox(userInitiated: true));
        await pumpEventQueue();
        expect(sent(), ['trip: Photo', 'work: Hello']);

        upload.complete();
        await stack.service.waitForOutboxFlush();
        expect(sent().last, 'trip: What is this?');
      });

      test('should upload to one chat at a time, oldest first', () async {
        final first = replies['First photo'] = Completer<void>();
        final second = replies['Second photo'] = Completer<void>();
        await write('trip', 'First photo', hasPhoto: true);
        await write('work', 'Second photo', hasPhoto: true);
        await write('work', 'Seen it?');
        await write('home', 'Hello');

        await connect();
        expect(sent(), ['trip: First photo', 'home: Hello']);

        first.complete();
        await pumpEventQueue();
        expect(sent().last, 'work: Second photo');
        expect(client.sentMessages, hasLength(3));

        second.complete();
        await stack.service.waitForOutboxFlush();
        expect(sent().last, 'work: Seen it?');
      });

      test('should retry a busy chat in order while another uploads', () async {
        final upload = replies['Photo'] = Completer<void>();
        final busy = replies['Hello'] = Completer<void>();
        await write('trip', 'Photo', hasPhoto: true);
        await write('work', 'Hello');
        await write('work', 'Anyone there?');
        await connect();
        busy.completeError(const ChatGatewayUnavailableException('Busy'));
        await pumpEventQueue();
        expect(sent(), ['trip: Photo', 'work: Hello']);
        expect(scheduler.pending.single.delay, const Duration(seconds: 1));

        replies.remove('Hello');
        scheduler.fireNext();
        await pumpEventQueue();
        expect(sent().skip(2), ['work: Hello', 'work: Anyone there?']);

        upload.complete();
        await stack.service.waitForOutboxFlush();
        expect(await stack.outbox.listNextPending(), isEmpty);
      });

      test('should resume the interrupted upload before a newer one', () async {
        final upload = replies['First photo'] = Completer<void>();
        await write('trip', 'First photo', hasPhoto: true);
        await write('trip', 'What is this?');
        await write('work', 'Second photo', hasPhoto: true);
        await connect();
        client.emitConnectionState(ChatGatewayConnectionState.disconnected);
        upload.completeError(_unavailable);
        await pumpEventQueue();
        expect(sent(), ['trip: First photo']);

        replies.remove('First photo');
        scheduler.fireNext();
        await pumpEventQueue();
        await stack.service.waitForOutboxFlush();

        expect(sent()[1], 'trip: First photo');
        expect(
          sent().skip(2),
          unorderedEquals(['trip: What is this?', 'work: Second photo']),
        );
      });

      test(
        'should wait only for the message on its way in that chat',
        () async {
          final upload = replies['Photo'] = Completer<void>();
          final hello = replies['Hello'] = Completer<void>();
          await write('trip', 'Photo', hasPhoto: true);
          await write('work', 'Hello');
          await connect();

          var isSent = false;
          final waiting = stack.service
              .waitForSend('work')
              .then((_) => isSent = true);
          await pumpEventQueue();
          expect(isSent, isFalse);

          hello.complete();
          await waiting;
          expect(upload.isCompleted, isFalse);
          upload.complete();
          await stack.service.waitForOutboxFlush();
        },
      );
    });

    test('should send queued messages while the sync is running', () async {
      final sync = client.pendingSync = Completer<ChatSyncSnapshot>();
      await stack.service.enqueueNewConversation('Written offline');

      final connected = stack.service.connect(_target());
      await pumpEventQueue();

      expect(client.syncCount, 1);
      expect(client.sentMessages.single.text, 'Written offline');
      sync.complete(ChatSyncSnapshot(conversations: const []));
      await connected;
      expect(client.sentMessages, hasLength(1));
      expect(await stack.outbox.listNextPending(), isEmpty);
    });

    test('should keep a queued message when its chat was deleted elsewhere '
        'before the sync finishes', () async {
      await stack.service.connect(_target());
      await stack.controller.submitMessage('Hello');
      await stack.service.waitForOutboxFlush();
      await stack.service.disconnect();
      await stack.service.enqueueMessage(
        conversationId: 'conv-1',
        rawText: 'Written offline',
      );
      final receipt = Completer<ChatSendReceipt>();
      client
        ..onSendMessage = ((_) => receipt.future)
        ..onSync = (_, _, _, _) async => ChatSyncSnapshot(
          conversations: const [],
          deletedConversationIds: const ['conv-1'],
        );

      final connected = stack.service.connect(_target());
      await pumpEventQueue();
      receipt.complete(
        ChatSendReceipt(
          conversationId: 'conv-1',
          clientMessageId: 'msg-2',
          deduplicated: false,
        ),
      );
      await connected;

      expect(client.sentMessages.last.text, 'Written offline');
      expect(await stack.conversations.findById('conv-1'), isNotNull);
    });

    test('should cancel a pending send retry on disconnect', () async {
      await stack.service.connect(_target());
      client.sendError = const ChatGatewayUnavailableException('Busy');
      await stack.controller.submitMessage('Keep this queued');
      await stack.service.waitForOutboxFlush();
      final retry = scheduler.pending.single;

      await stack.service.disconnect();
      retry.callback();
      await _settle();

      expect(client.sentMessages, hasLength(1));
      expect(
        (await stack.outbox.listNextPending()).single.text,
        'Keep this queued',
      );
      expect(scheduler.pending, isEmpty);
    });

    test(
      'should retire a scheduled retry when a new send drains the queue',
      () async {
        await stack.service.connect(_target());
        client.sendError = const ChatGatewayUnavailableException('Busy');
        await stack.controller.submitMessage('First');
        await stack.service.waitForOutboxFlush();
        final retry = scheduler.pending.single;
        client.sendError = null;

        await stack.controller.submitMessage('Second');
        await stack.service.waitForOutboxFlush();
        await stack.service.enqueueNewConversation('Still pending');
        retry.callback();
        await stack.service.waitForOutboxFlush();

        expect(client.sentMessages.map((item) => item.text), [
          'First',
          'First',
          'Second',
        ]);
        expect(scheduler.pending, isEmpty);
      },
    );

    test(
      'should expedite sends and preserve offline IDs, order and files',
      () async {
        client.connectError = _unavailable;
        await stack.service.connect(_target());
        final file = OutgoingAttachment(
          name: 'café.bin',
          mimeType: 'application/octet-stream',
          bytes: Uint8List.fromList([0, 255, 64]),
        );
        expect(
          await stack.controller.submitMessage('départ', attachments: [file]),
          isTrue,
        );
        await _settle();
        expect(client.connectedTargets, hasLength(2));
        stack.clock.advance(const Duration(seconds: 1));
        await stack.service.enqueueMessage(
          conversationId: 'conv-1',
          rawText: '東京',
        );
        network.report(ChatNetwork.offline);
        await stack.service.flushOutbox();
        expect(scheduler.pending, isEmpty);
        expect(client.sentMessages, isEmpty);
        client.connectError = null;
        network.report(_wifi);
        scheduler.fireNext();
        await _settle();
        await stack.service.waitForOutboxFlush();
        expect(client.sentMessages, [
          RecordedChatSend(
            conversationId: 'conv-1',
            clientMessageId: 'msg-1',
            text: 'départ',
            attachments: [file],
          ),
          const RecordedChatSend(
            conversationId: 'conv-1',
            clientMessageId: 'msg-2',
            text: '東京',
          ),
        ]);
      },
    );
  });
}
