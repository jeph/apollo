import 'dart:developer' as developer;

import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/config/domain/log_level.dart';

final class DeveloperLogSink implements LogSink {
  const new();

  @override
  void write(LogEntry entry) {
    developer.log(
      entry.message,
      name: entry.tag,
      level: _numericLevel(entry.level),
      error: entry.error,
      stackTrace: entry.stackTrace,
    );
  }

  int _numericLevel(LogLevel level) {
    return switch (level) {
      LogLevel.debug => 500,
      LogLevel.info => 800,
      LogLevel.warning => 900,
      LogLevel.error => 1000,
    };
  }
}
