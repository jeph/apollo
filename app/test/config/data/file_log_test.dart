import 'dart:convert';
import 'dart:io';

import 'package:apollo/config/data/file_log.dart';
import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/config/domain/log_level.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:flutter_test/flutter_test.dart';

LogEntry _warning(String message, {Object? error}) => LogEntry(
  level: LogLevel.warning,
  message: message,
  tag: 'gateway',
  error: error,
);

void main() {
  group('FileLog', () {
    late Directory directory;
    late DateTime now;

    FileLog open({int maxBytes = 1000}) => FileLog(
      directory: () async => directory,
      now: () => now,
      maxBytes: maxBytes,
    );

    setUp(() {
      directory = Directory.systemTemp.createTempSync('apollo-log');
      addTearDown(() => directory.deleteSync(recursive: true));
      now = DateTime.utc(2026, 12, 25, 10);
    });

    test('should be empty before anything is logged', () async {
      expect(await open().read(), isEmpty);
    });

    test('should keep entries after the app restarts', () async {
      final before = open()..write(_warning('Dropped 🔌 früh'));
      await before.read();
      now = now.add(const Duration(hours: 1));

      final after = open()..write(_warning('Dropped again'));

      expect(
        await after.read(),
        '2026-12-25T10:00:00.000Z WARNING gateway: Dropped 🔌 früh\n'
        '2026-12-25T11:00:00.000Z WARNING gateway: Dropped again\n',
      );
    });

    test(
      'should leave out the text of errors that can quote messages',
      () async {
        final log = open()
          ..write(
            _warning(
              'Failed',
              error: const FormatException('bad', '{"text":"my secret"}'),
            ),
          )
          ..write(
            _warning(
              'Failed',
              error: const RpcTransportException('wss://relay.example/mbx-1'),
            ),
          );

        expect(
          await log.read(),
          '2026-12-25T10:00:00.000Z WARNING gateway: Failed: FormatException\n'
          '2026-12-25T10:00:00.000Z WARNING gateway: Failed: '
          'RpcTransportException\n',
        );
      },
    );

    test('should keep the detail of errors that are safe to share', () async {
      final log = open()
        ..write(
          _warning(
            'Dropped',
            error: const RpcTransportException(
              'wss://relay.example/mbx-1',
              logDetail: 'close code 1001',
            ),
          ),
        );

      expect(
        await log.read(),
        endsWith('Dropped: RpcTransportException: close code 1001\n'),
      );
    });

    test('should keep the stack trace of an uncaught error', () async {
      final log = open()
        ..write(
          LogEntry(
            level: LogLevel.error,
            message: 'Uncaught error',
            tag: 'app',
            error: StateError('private'),
            stackTrace: StackTrace.fromString('#0 first\n#1 second\n'),
          ),
        );

      expect(
        await log.read(),
        '2026-12-25T10:00:00.000Z ERROR app: Uncaught error: StateError\n'
        '  #0 first\n'
        '  #1 second\n',
      );
    });

    test('should sum up an entry that keeps repeating', () async {
      final log = open();
      for (var i = 0; i < 100; i++) {
        log.write(_warning('Could not connect'));
        now = now.add(const Duration(seconds: 15));
      }
      log.write(_warning('Dropped'));

      expect(
        await log.read(),
        '2026-12-25T10:00:00.000Z WARNING gateway: Could not connect\n'
        '2026-12-25T10:24:45.000Z The entry above repeated, '
        '99x until this time\n'
        '2026-12-25T10:25:00.000Z WARNING gateway: Dropped\n',
      );
    });

    test('should show the time of each drop when they are far apart', () async {
      final log = open()..write(_warning('Dropped'));
      now = now.add(const Duration(minutes: 1));
      log.write(_warning('Dropped'));

      expect(LineSplitter.split(await log.read()), hasLength(2));
    });

    test('should drop the oldest entries when it is full', () async {
      final log = open();
      for (var i = 0; i < 500; i++) {
        log.write(_warning('Drop $i'));
      }

      final text = await log.read();

      expect(utf8.encode(text).length, lessThanOrEqualTo(2000));
      expect(text, isNot(contains('Drop 0\n')));
      expect(LineSplitter.split(text).map((line) => line.split(' ').last), [
        for (var i = 500 - LineSplitter.split(text).length; i < 500; i++) '$i',
      ]);
    });

    test('should not fail when the device cannot store it', () async {
      final log = FileLog(
        directory: () async => throw const FileSystemException('disk full'),
        now: () => now,
      )..write(_warning('Dropped'));

      expect(await log.read(), isEmpty);
    });
  });
}
