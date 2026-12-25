import 'package:apollo/config/data/developer_log_sink.dart';
import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/config/domain/log_level.dart';

const quietLogger = FilteringAppLogger(
  minimumLevel: LogLevel.error,
  sink: DeveloperLogSink(),
);

final class RecordingLogSink implements LogSink {
  final entries = <LogEntry>[];

  late final logger = FilteringAppLogger(
    minimumLevel: LogLevel.debug,
    sink: this,
  );

  @override
  void write(LogEntry entry) => entries.add(entry);
}
