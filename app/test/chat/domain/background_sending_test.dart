import 'dart:async';

import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/chat_fakes.dart';

const _unavailable = ChatGatewayUnavailableException('Relay unreachable');

void main() {
  late FakeBackgroundSending system;
  late TestChatStack stack;

  setUp(() async {
    system = FakeBackgroundSending();
    stack = await TestChatStack.open(backgroundSending: system);
    await stack.service.connect(testGatewayTarget());
  });

  Future<Completer<ChatSendReceipt>> startSending(String text) async {
    final receipt = Completer<ChatSendReceipt>();
    stack.gatewayClient.onSendMessage = (_) => receipt.future;
    await stack.controller.submitMessage(text);
    await pumpEventQueue();
    return receipt;
  }

  Future<void> leave() async {
    stack.service.setForeground(active: false, suspendConnection: true);
    await pumpEventQueue();
  }

  Future<void> waitFor(Duration delay) async {
    stack.delayScheduler.pending
        .singleWhere((timer) => timer.delay == delay)
        .fire();
    await pumpEventQueue();
  }

  final accepted = ChatSendReceipt(deduplicated: false, pending: true);

  group('Sending in the background', () {
    test('should stay connected until the message is sent', () async {
      final receipt = await startSending('Look at this video');
      await leave();

      await waitFor(defaultBackgroundDisconnectDelay);
      expect(stack.gatewayClient.disconnectCount, 0);
      expect(system.isActive, isTrue);

      receipt.complete(accepted);
      await pumpEventQueue();
      expect(stack.gatewayClient.disconnectCount, 1);
      expect(system.isActive, isFalse);
    });

    test('should keep the usual grace period after a quick send', () async {
      final receipt = await startSending('Hi');
      await leave();

      receipt.complete(accepted);
      await pumpEventQueue();
      expect(system.isActive, isFalse);
      expect(stack.gatewayClient.disconnectCount, 0);

      await waitFor(defaultBackgroundDisconnectDelay);
      expect(stack.gatewayClient.disconnectCount, 1);
    });

    test('should not give up on a long upload that is still moving', () async {
      await startSending('Look at this video');
      await leave();
      await waitFor(defaultBackgroundDisconnectDelay);

      await waitFor(backgroundSendCheckInterval);
      await waitFor(backgroundSendCheckInterval);

      expect(stack.gatewayClient.disconnectCount, 0);
      expect(system.isActive, isTrue);
    });

    test('should send after reconnecting in the background', () async {
      final interrupted = await startSending('Look at this video');
      await leave();
      await waitFor(defaultBackgroundDisconnectDelay);

      final resumed = Completer<ChatSendReceipt>();
      stack.gatewayClient
        ..onSendMessage = ((_) => resumed.future)
        ..emitConnectionState(ChatGatewayConnectionState.disconnected);
      interrupted.completeError(_unavailable);
      await pumpEventQueue();
      await waitFor(Duration.zero);
      expect(stack.gatewayClient.sentMessages, hasLength(2));
      expect(system.isActive, isTrue);

      resumed.complete(accepted);
      await pumpEventQueue();
      expect(stack.gatewayClient.disconnectCount, 1);
      expect(system.isActive, isFalse);
    });

    test('should stop trying when Hermes stays out of reach', () async {
      stack.gatewayClient
        ..connectError = _unavailable
        ..emitConnectionState(ChatGatewayConnectionState.disconnected);
      await pumpEventQueue();
      await waitFor(Duration.zero);
      await stack.controller.submitMessage('Are you there?');
      await leave();
      expect(system.isActive, isTrue);
      await waitFor(defaultBackgroundDisconnectDelay);

      await waitFor(backgroundSendCheckInterval);

      expect(system.isActive, isFalse);
      expect(stack.delayScheduler.pending, isEmpty);
      expect(
        (await stack.outbox.listNextPending()).single.text,
        'Are you there?',
      );
    });

    test('should not hold the connection for a message that failed', () async {
      final receipt = await startSending('Too much');
      receipt.completeError(const ChatSendRejectedException('Too long'));
      await pumpEventQueue();
      await leave();
      expect(system.isActive, isFalse);

      await waitFor(defaultBackgroundDisconnectDelay);

      expect(stack.gatewayClient.disconnectCount, 1);
    });

    test('should hand over to the open app and back', () async {
      await startSending('Look at this video');
      await leave();
      await waitFor(defaultBackgroundDisconnectDelay);

      stack.service.setForeground(active: true);
      expect(system.isActive, isFalse);
      expect(stack.delayScheduler.pending, isEmpty);
      expect(stack.gatewayClient.disconnectCount, 0);

      await leave();
      expect(system.isActive, isTrue);
      expect(
        stack.delayScheduler.pending.single.delay,
        defaultBackgroundDisconnectDelay,
      );
    });

    test('should stop when the device is unpaired', () async {
      await startSending('Look at this video');
      await leave();
      await waitFor(defaultBackgroundDisconnectDelay);

      await stack.service.disconnect();

      expect(system.isActive, isFalse);
      expect(stack.delayScheduler.pending, isEmpty);
    });
  });
}
