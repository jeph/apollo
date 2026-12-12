import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/config/domain/log_level.dart';
import 'package:flutter_test/flutter_test.dart';

final class _RecordingLogSink implements LogSink {
  final List<LogEntry> entries = [];

  @override
  void write(LogEntry entry) {
    entries.add(entry);
  }
}

void main() {
  group('FilteringAppLogger', () {
    test('should emit all log levels when minimum level is debug', () {
      final sink = _RecordingLogSink();
      final logger = FilteringAppLogger(
        minimumLevel: LogLevel.debug,
        sink: sink,
      );
      const failure = FormatException('bad payload');

      logger
        ..debug('debug msg', tag: 'net')
        ..info('info msg', tag: 'app')
        ..warning('warn msg', tag: 'sync', error: failure)
        ..error('error msg', tag: 'crypto', error: failure);

      expect(sink.entries, const [
        LogEntry(level: LogLevel.debug, message: 'debug msg', tag: 'net'),
        LogEntry(level: LogLevel.info, message: 'info msg', tag: 'app'),
        LogEntry(
          level: LogLevel.warning,
          message: 'warn msg',
          tag: 'sync',
          error: failure,
        ),
        LogEntry(
          level: LogLevel.error,
          message: 'error msg',
          tag: 'crypto',
          error: failure,
        ),
      ]);
    });

    test('should suppress debug and info entries when minimum is warning', () {
      final sink = _RecordingLogSink();
      FilteringAppLogger(minimumLevel: LogLevel.warning, sink: sink)
        ..debug('debug msg', tag: 'net')
        ..info('info msg', tag: 'app')
        ..warning('warn msg', tag: 'sync')
        ..error('error msg', tag: 'crypto');

      expect(sink.entries, const [
        LogEntry(level: LogLevel.warning, message: 'warn msg', tag: 'sync'),
        LogEntry(level: LogLevel.error, message: 'error msg', tag: 'crypto'),
      ]);
    });
  });
}
