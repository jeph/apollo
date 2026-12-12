sealed class ChatException implements Exception {
  const new(this.message);

  final String message;

  String get errorType => switch (this) {
    ChatGatewayUnavailableException() => 'ChatGatewayUnavailableException',
    ChatSendRejectedException() => 'ChatSendRejectedException',
    ChatUnauthorizedException() => 'ChatUnauthorizedException',
  };

  @override
  String toString() => '$errorType: $message';
}

final class ChatGatewayUnavailableException extends ChatException {
  const new(super.message);
}

final class ChatSendRejectedException extends ChatException {
  const new(super.message);
}

final class ChatUnauthorizedException extends ChatException {
  const new(super.message);
}
