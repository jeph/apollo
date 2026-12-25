import 'package:apollo/config/domain/log_level.dart';
import 'package:meta/meta.dart';

@immutable
final class const LogEntry({
  required final LogLevel level,
  required final String message,
  required final String tag,
  final Object? error,
  final StackTrace? stackTrace,
}) {
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LogEntry &&
          other.level == level &&
          other.message == message &&
          other.tag == tag &&
          other.error == error &&
          other.stackTrace == stackTrace;

  @override
  int get hashCode => Object.hash(level, message, tag, error, stackTrace);

  @override
  String toString() =>
      'LogEntry(level: $level, tag: $tag, message: $message, error: $error)';
}

abstract interface class LogSink() {
  void write(LogEntry entry);
}

abstract interface class LogHistory() {
  Future<String> read();
}

abstract interface class LoggableError() {
  /// Never holds messages, addresses or credentials, because people share it.
  String? get logDetail;
}

final class const FanOutLogSink(final List<LogSink> _sinks) implements LogSink {
  @override
  void write(LogEntry entry) {
    for (final sink in _sinks) {
      sink.write(entry);
    }
  }
}

abstract interface class AppLogger() {
  void debug(String message, {required String tag});

  void info(String message, {required String tag});

  void warning(
    String message, {
    required String tag,
    Object? error,
    StackTrace? stackTrace,
  });

  void error(
    String message, {
    required String tag,
    Object? error,
    StackTrace? stackTrace,
  });
}

final class const FilteringAppLogger({
  required final LogLevel minimumLevel,
  required final LogSink sink,
}) implements AppLogger {
  @override
  void debug(String message, {required String tag}) {
    _emit(LogLevel.debug, message, tag: tag);
  }

  @override
  void info(String message, {required String tag}) {
    _emit(LogLevel.info, message, tag: tag);
  }

  @override
  void warning(
    String message, {
    required String tag,
    Object? error,
    StackTrace? stackTrace,
  }) {
    _emit(
      LogLevel.warning,
      message,
      tag: tag,
      error: error,
      stackTrace: stackTrace,
    );
  }

  @override
  void error(
    String message, {
    required String tag,
    Object? error,
    StackTrace? stackTrace,
  }) {
    _emit(
      LogLevel.error,
      message,
      tag: tag,
      error: error,
      stackTrace: stackTrace,
    );
  }

  void _emit(
    LogLevel level,
    String message, {
    required String tag,
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (!minimumLevel.allows(level)) return;

    sink.write(
      LogEntry(
        level: level,
        message: message,
        tag: tag,
        error: error,
        stackTrace: stackTrace,
      ),
    );
  }
}
