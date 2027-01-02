import 'dart:ffi';

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/shared/native/apollo_shared.dart';
import 'package:flutter/services.dart';

@Native<Int32 Function()>(
  symbol: 'apollo_picture_edge',
  assetId: apolloShared,
  isLeaf: true,
)
external int _longestEdge();

/// Pictures of a display, without Apollo's own windows.
final class const DesktopScreen(final MethodChannel _channel) {
  /// Never makes the system ask the user.
  Future<bool> isAllowed() async =>
      (await _channel.invokeMethod<bool>('isAllowed'))!;

  /// Doesn't wait for the user's answer, which [capture] depends on.
  Future<void> request() => _channel.invokeMethod('ask');

  Future<ScreenCapture> capture(String display) async {
    try {
      final taken = await _channel.invokeMapMethod<String, Object?>('take', {
        'display': display,
        'longestEdge': callKotlin(_longestEdge),
        'maxBytes': maxScreenCaptureBytes,
      });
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
