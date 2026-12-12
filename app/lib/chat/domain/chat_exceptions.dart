import 'package:apollo/chat/domain/chat_models.dart';

sealed class ChatException implements Exception {
  const new(this.message);

  final String message;

  String get errorType => switch (this) {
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

final class ChatGatewayUnavailableException extends ChatException {
  const new(super.message, {this.reason = ChatUnreachableReason.hermes});

  final ChatUnreachableReason reason;
}

final class ChatAttachmentUnavailableException extends ChatException {
  const new(super.message);
}

final class ChatSendRejectedException extends ChatException {
  const new(super.message);
}

final class ChatConversationNotFoundException extends ChatException {
  const new(super.message);
}

final class ChatConversationConflictException extends ChatException {
  const new(super.message);
}

final class ChatUnauthorizedException extends ChatException {
  const new(super.message);
}
