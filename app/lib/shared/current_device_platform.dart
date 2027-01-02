import 'package:apollo/shared/device_platform.dart';
import 'package:flutter/foundation.dart';

DevicePlatform currentDevicePlatform() => switch (defaultTargetPlatform) {
  TargetPlatform.android => DevicePlatform.android,
  TargetPlatform.macOS => DevicePlatform.macos,
  TargetPlatform.windows => DevicePlatform.windows,
  final other => throw UnsupportedError(
    'There is no assistant on ${other.name}',
  ),
};
