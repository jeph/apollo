import 'dart:typed_data';

import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:meta/meta.dart';

enum ChatTurnStatus { started, finished, stopped, failed }

enum ChatGatewayConnectionState { disconnected, connecting, connected }

@immutable
final class ChatGatewayTarget {
  new({
    required this.relayUri,
    required this.mailboxId,
    required this.deviceId,
    required this.deviceSecret,
    required this.pluginPublicKey,
  }) {
    if (mailboxId.trim().isEmpty) {
      throw ArgumentError.value(mailboxId, 'mailboxId', 'must not be empty');
    }
    if (deviceId.trim().isEmpty) {
      throw ArgumentError.value(deviceId, 'deviceId', 'must not be empty');
    }
  }

  final Uri relayUri;
  final String mailboxId;
  final String deviceId;
  final Uint8List deviceSecret;
  final Uint8List pluginPublicKey;
}

@immutable
final class ChatSendReceipt {
  new({
    required String conversationId,
    required String clientMessageId,
    required this.deduplicated,
  }) : conversationId = validateConversationId(conversationId),
       clientMessageId = validateClientMessageId(clientMessageId);

  final String conversationId;
  final String clientMessageId;
  final bool deduplicated;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatSendReceipt &&
            other.conversationId == conversationId &&
            other.clientMessageId == clientMessageId &&
            other.deduplicated == deduplicated);
  }

  @override
  int get hashCode =>
      Object.hash(conversationId, clientMessageId, deduplicated);
}

@immutable
final class ChatStopReceipt {
  new({required String conversationId, required this.stopped})
    : conversationId = validateConversationId(conversationId);

  final String conversationId;
  final bool stopped;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatStopReceipt &&
            other.conversationId == conversationId &&
            other.stopped == stopped);
  }

  @override
  int get hashCode => Object.hash(conversationId, stopped);
}

@immutable
sealed class ChatGatewayEvent {
  const new();
}

@immutable
final class ChatTurnEvent extends ChatGatewayEvent {
  new({
    required String conversationId,
    required this.status,
    required DateTime timestamp,
    String? clientMessageId,
    this.error,
  }) : conversationId = validateConversationId(conversationId),
       timestamp = timestamp.toUtc(),
       clientMessageId = clientMessageId == null
           ? null
           : validateClientMessageId(clientMessageId);

  final String conversationId;
  final ChatTurnStatus status;
  final DateTime timestamp;
  final String? clientMessageId;
  final String? error;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatTurnEvent &&
            other.conversationId == conversationId &&
            other.status == status &&
            other.timestamp == timestamp &&
            other.clientMessageId == clientMessageId &&
            other.error == error);
  }

  @override
  int get hashCode =>
      Object.hash(conversationId, status, timestamp, clientMessageId, error);
}

@immutable
final class ChatIncomingMessageEvent extends ChatGatewayEvent {
  const new(this.message);

  final IncomingChatMessage message;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatIncomingMessageEvent && other.message == message);
  }

  @override
  int get hashCode => message.hashCode;
}

@immutable
final class ChatDeltaEvent extends ChatGatewayEvent {
  new({
    required String conversationId,
    required this.delta,
    required DateTime timestamp,
    this.reset = false,
  }) : conversationId = validateConversationId(conversationId),
       timestamp = timestamp.toUtc();

  final String conversationId;
  final String delta;
  final DateTime timestamp;
  final bool reset;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatDeltaEvent &&
            other.conversationId == conversationId &&
            other.delta == delta &&
            other.timestamp == timestamp &&
            other.reset == reset);
  }

  @override
  int get hashCode => Object.hash(conversationId, delta, timestamp, reset);
}

abstract interface class ChatGatewayClient {
  Stream<ChatGatewayEvent> get events;

  Stream<ChatGatewayConnectionState> get connectionStates;

  ChatGatewayConnectionState get connectionState;

  Future<void> connect(ChatGatewayTarget target);

  Future<ChatSendReceipt> sendMessage({
    required String conversationId,
    required String clientMessageId,
    required String text,
  });

  Future<ChatStopReceipt> stopTurn({required String conversationId});

  Future<void> disconnect();
}

abstract interface class ChatIdGenerator {
  String nextConversationId();

  String nextClientMessageId();
}

abstract interface class ChatClock {
  DateTime now();
}
