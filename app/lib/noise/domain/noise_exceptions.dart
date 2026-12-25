import 'package:apollo/config/domain/app_logger.dart';

sealed class NoiseSessionException implements Exception, LoggableError {
  const new(this.message);

  final String message;

  @override
  String get logDetail => message;

  String get errorType => switch (this) {
    NoiseHandshakeFailedException() => 'NoiseHandshakeFailedException',
    NoiseAuthenticationException() => 'NoiseAuthenticationException',
    NoiseStateException() => 'NoiseStateException',
    InvalidFrameException() => 'InvalidFrameException',
    MessageTooLargeException() => 'MessageTooLargeException',
    TruncatedMessageException() => 'TruncatedMessageException',
  };

  @override
  String toString() => '$errorType: $message';
}

final class NoiseHandshakeFailedException extends NoiseSessionException {
  const new(super.message);
}

final class NoiseAuthenticationException extends NoiseSessionException {
  const new(super.message);
}

final class NoiseStateException extends NoiseSessionException {
  const new(super.message);
}

final class InvalidFrameException extends NoiseSessionException {
  const new(super.message);
}

final class MessageTooLargeException extends NoiseSessionException {
  const new(super.message);
}

final class TruncatedMessageException extends NoiseSessionException {
  const new(super.message);
}
