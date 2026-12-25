import 'dart:convert';
import 'dart:io';

import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/config/domain/log_level.dart';
import 'package:path_provider/path_provider.dart';

const int _maxFileBytes = 64 * 1024;
const _maxMessageLength = 300;
const _maxStackFrames = 30;
const _repeatWindow = Duration(minutes: 1);

FileLog openDeviceLog() =>
    FileLog(directory: getApplicationCacheDirectory, now: DateTime.now);

/// Holds up to two files of the newest entries. The text of an error is left
/// out unless it is a [LoggableError], because it can quote messages or
/// addresses.
final class FileLog implements LogSink, LogHistory {
  new({
    required this._directory,
    required this._now,
    this._maxBytes = _maxFileBytes,
  });

  final Future<Directory> Function() _directory;
  final DateTime Function() _now;
  final int _maxBytes;

  Future<void> _writing = Future<void>.syncValue(null);
  String? _lastText;
  DateTime? _lastAt;
  int _repeats = 0;

  @override
  void write(LogEntry entry) {
    final text = _describe(entry);
    final now = _now();
    final isRepeat =
        text == _lastText && now.difference(_lastAt!) < _repeatWindow;
    if (isRepeat) {
      _repeats++;
      _lastAt = now;
      return;
    }
    _writeRepeats();
    _lastText = text;
    _lastAt = now;
    _enqueue(now, text);
  }

  @override
  Future<String> read() async {
    _writeRepeats();
    await _writing;
    try {
      final (:current, :older) = await _files();
      return [
        for (final file in [older, current])
          if (file.existsSync()) await file.readAsString(),
      ].join();
    } on Exception {
      return '';
    }
  }

  void _writeRepeats() {
    if (_repeats == 0) return;
    _enqueue(
      _lastAt!,
      'The entry above repeated, ${_repeats}x until this time',
    );
    _repeats = 0;
  }

  void _enqueue(DateTime at, String text) {
    final line = '${at.toUtc().toIso8601String()} $text\n';
    _writing = _writing.then((_) => _append(line));
  }

  Future<void> _append(String line) async {
    try {
      final (:current, :older) = await _files();
      final size = current.existsSync() ? await current.length() : 0;
      if (size > 0 && size + utf8.encode(line).length > _maxBytes) {
        await current.rename(older.path);
      }
      await current.writeAsString(line, mode: FileMode.append, flush: true);
    } on Exception {
      // Reporting it would log again.
    }
  }

  Future<({File current, File older})> _files() async {
    final path = (await _directory()).path;
    return (
      current: File('$path/apollo.log'),
      older: File('$path/apollo.older.log'),
    );
  }
}

String _describe(LogEntry entry) {
  final message = entry.message.replaceAll(RegExp(r'\s+'), ' ');
  final error = switch (entry.error) {
    null => null,
    LoggableError(:final runtimeType, :final logDetail?) =>
      '$runtimeType: $logDetail',
    final error => '${error.runtimeType}',
  };
  final summary = [
    '${entry.level.name.toUpperCase()} ${entry.tag}',
    if (message.length > _maxMessageLength)
      '${message.substring(0, _maxMessageLength)}…'
    else
      message,
    ?error,
  ].join(': ');
  if (entry.level != LogLevel.error) return summary;
  final frames = LineSplitter.split('${entry.stackTrace ?? ''}')
      .where((frame) => frame.isNotEmpty)
      .take(_maxStackFrames);
  return [summary, ...frames].join('\n  ');
}
