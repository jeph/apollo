import 'package:apollo/pilot/domain/pilot_platform.dart';
import 'package:flutter/foundation.dart';

PilotPlatform devicePilotPlatform() => switch (defaultTargetPlatform) {
  TargetPlatform.android => PilotPlatform.android,
  TargetPlatform.macOS => PilotPlatform.macos,
  TargetPlatform.windows => PilotPlatform.windows,
  final other => throw UnsupportedError('Pilot does not run on ${other.name}'),
};
