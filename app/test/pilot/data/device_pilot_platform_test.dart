import 'package:apollo/pilot/data/device_pilot_platform.dart';
import 'package:apollo/pilot/domain/pilot_platform.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('The platform that Pilot runs on', () {
    for (final (device, expected) in [
      (TargetPlatform.android, PilotPlatform.android),
      (TargetPlatform.macOS, PilotPlatform.macos),
      (TargetPlatform.windows, PilotPlatform.windows),
    ]) {
      test('should be ${expected.name} on ${device.name}', () {
        debugDefaultTargetPlatformOverride = device;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        expect(devicePilotPlatform(), expected);
      });
    }
  });
}
