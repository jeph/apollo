import 'package:apollo/config/data/uncaught_errors.dart';
import 'package:apollo/config/domain/log_level.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/recording_log_sink.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('logUncaughtErrors', () {
    test('should log errors and still report them as before', () {
      final previousFlutter = FlutterError.onError;
      final previousPlatform = PlatformDispatcher.instance.onError;
      addTearDown(() {
        FlutterError.onError = previousFlutter;
        PlatformDispatcher.instance.onError = previousPlatform;
      });
      final reported = <Object>[];
      FlutterError.onError = (details) => reported.add(details.exception);
      final sink = RecordingLogSink();
      final flutterError = StateError('layout');
      final uncaught = StateError('async');

      logUncaughtErrors(sink.logger);
      FlutterError.reportError(FlutterErrorDetails(exception: flutterError));
      final handled = PlatformDispatcher.instance.onError!(
        uncaught,
        StackTrace.empty,
      );

      expect(sink.entries.map((entry) => (entry.level, entry.error)), [
        (LogLevel.error, flutterError),
        (LogLevel.error, uncaught),
      ]);
      expect(reported, [flutterError]);
      expect(handled, isFalse);
    });
  });
}
