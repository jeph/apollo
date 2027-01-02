import 'package:apollo/shared/current_device_platform.dart';
import 'package:apollo/shared/device_platform.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('The platform of this device', () {
    for (final (device, expected) in [
      (TargetPlatform.android, DevicePlatform.android),
      (TargetPlatform.macOS, DevicePlatform.macos),
      (TargetPlatform.windows, DevicePlatform.windows),
    ]) {
      test('should be ${expected.name} on ${device.name}', () {
        debugDefaultTargetPlatformOverride = device;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        expect(currentDevicePlatform(), expected);
      });
    }
  });
}
