import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:flutter/services.dart';

/// Pictures of a display, without Apollo's own windows.
final class const DesktopScreen(final MethodChannel _channel) {
  /// Doesn't wait for the user's answer, which [capture] depends on.
  Future<void> request() => _channel.invokeMethod('ask');

  Future<ScreenCapture> capture(String display) async {
    try {
      final taken = await _channel.invokeMapMethod<String, Object?>(
        'take',
        display,
      );
      return (
        image: taken!['image']! as Uint8List,
        app: taken['frontApp'] as String?,
      );
    } on PlatformException catch (error) {
      throw ScreenCaptureFailure.values.asNameMap()[error.code] ??
          ScreenCaptureFailure.failed;
    }
  }
}
