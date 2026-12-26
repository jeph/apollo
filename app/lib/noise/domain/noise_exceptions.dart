import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/shared/named_exception.dart';

sealed class const NoiseSessionException(super.message)
    extends NamedException
    implements LoggableError {
  @override
  String get logDetail => message;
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
