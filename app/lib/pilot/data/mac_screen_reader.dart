import 'dart:async';

import 'package:apollo/pilot/domain/screen_reader.dart';
import 'package:flutter/services.dart';

/// The Mac prepares itself before it reads for the first time, which can take
/// minutes. Nobody waits that long.
const _longestReading = Duration(seconds: 10);

final class const MacScreenReader(final MethodChannel _channel)
    implements ScreenReader {
  @override
  Future<ScreenText> read(String display) async {
    try {
      final text = await _channel
          .invokeMethod<Object?>('read', display)
          .timeout(_longestReading);
      return _decodeText(text);
    } on PlatformException catch (error) {
      throw ScreenReaderFailure.values.asNameMap()[error.code] ??
          ScreenReaderFailure.failed;
    } on TimeoutException {
      throw ScreenReaderFailure.failed;
    }
  }
}

ScreenText _decodeText(Object? value) => switch (value) {
  {'frontApp': final String? frontApp, 'lines': final List<Object?> lines} => (
    frontApp: frontApp,
    lines: [for (final line in lines) _decodeLine(line)],
  ),
  _ => throw FormatException('Unexpected text', value),
};

ScreenLine _decodeLine(Object? value) => switch (value) {
  {
    'text': final String text,
    'left': final double left,
    'top': final double top,
    'right': final double right,
    'bottom': final double bottom,
  } =>
    ScreenLine(text, (left: left, top: top, right: right, bottom: bottom)),
  _ => throw FormatException('Unexpected line', value),
};
