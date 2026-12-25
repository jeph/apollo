import 'package:apollo/config/domain/app_logger.dart';
import 'package:flutter/foundation.dart';

const _tag = 'app';

void logUncaughtErrors(AppLogger log) {
  final reportFlutterError = FlutterError.onError;
  FlutterError.onError = (details) {
    log.error(
      'Flutter reported an error',
      tag: _tag,
      error: details.exception,
      stackTrace: details.stack,
    );
    reportFlutterError?.call(details);
  };
  PlatformDispatcher.instance.onError = (error, stackTrace) {
    log.error(
      'Uncaught error',
      tag: _tag,
      error: error,
      stackTrace: stackTrace,
    );
    return false;
  };
}
