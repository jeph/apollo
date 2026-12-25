import 'package:apollo/config/domain/app_logger.dart';

sealed class const NoiseSessionException(final String message)
    implements Exception, LoggableError {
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

final class const NoiseHandshakeFailedException(super.message)
    extends NoiseSessionException;

final class const NoiseAuthenticationException(super.message)
    extends NoiseSessionException;

final class const NoiseStateException(super.message)
    extends NoiseSessionException;

final class const InvalidFrameException(super.message)
    extends NoiseSessionException;

final class const MessageTooLargeException(super.message)
    extends NoiseSessionException;

final class const TruncatedMessageException(super.message)
    extends NoiseSessionException;
