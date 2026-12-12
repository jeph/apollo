import 'dart:developer' as developer;

import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/config/domain/log_level.dart';

final class DeveloperLogSink implements LogSink {
  const new();

  static const _debugLevel = 500;
  static const _infoLevel = 800;
  static const _warningLevel = 900;
  static const _errorLevel = 1000;

  @override
  void write(LogEntry entry) {
    developer.log(
      entry.message,
      name: entry.tag ?? 'apollo',
      level: _numericLevel(entry.level),
      error: entry.error,
      stackTrace: entry.stackTrace,
    );
  }

  int _numericLevel(LogLevel level) {
    return switch (level) {
      LogLevel.debug => _debugLevel,
      LogLevel.info => _infoLevel,
      LogLevel.warning => _warningLevel,
      LogLevel.error => _errorLevel,
    };
  }
}
