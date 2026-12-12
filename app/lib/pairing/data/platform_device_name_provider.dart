import 'package:apollo/pairing/domain/pairing_constants.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:flutter/foundation.dart';

final class PlatformDeviceNameProvider implements DeviceNameProvider {
  const new();

  @override
  String resolveDeviceName() {
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS => 'iPhone',
      TargetPlatform.android => 'Android Phone',
      TargetPlatform.macOS => 'Mac',
      TargetPlatform.linux => 'Linux',
      TargetPlatform.windows => 'Windows',
      TargetPlatform.fuchsia => defaultDeviceName,
    };
  }
}
