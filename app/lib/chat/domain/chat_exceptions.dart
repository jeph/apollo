import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';

sealed class const ChatException(final String message) implements Exception {
  String get errorType => switch (this) {
    ChatVersionMismatchException() => 'ChatVersionMismatchException',
    ChatGatewayUnavailableException() => 'ChatGatewayUnavailableException',
    ChatSendRejectedException() => 'ChatSendRejectedException',
    ChatAttachmentUnavailableException() =>
      'ChatAttachmentUnavailableException',
    ChatConversationNotFoundException() => 'ChatConversationNotFoundException',
    ChatConversationConflictException() => 'ChatConversationConflictException',
    ChatUnauthorizedException() => 'ChatUnauthorizedException',
  };

  @override
  String toString() => '$errorType: $message';
}

final class const ChatGatewayUnavailableException(
  super.message, {
  final ChatUnreachableReason reason = ChatUnreachableReason.hermes,
}) extends ChatException;

final class const ChatVersionMismatchException(
  super.message, {
  required final ProtocolMismatch mismatch,
}) extends ChatGatewayUnavailableException;

final class const ChatAttachmentUnavailableException(super.message)
    extends ChatException;

final class const ChatSendRejectedException(super.message)
    extends ChatException;

final class const ChatConversationNotFoundException(super.message)
    extends ChatException;

final class const ChatConversationConflictException(super.message)
    extends ChatException;

final class const ChatUnauthorizedException(super.message)
    extends ChatException;
