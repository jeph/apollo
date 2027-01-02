import 'package:apollo/pilot/domain/pilot_limits.dart';
import 'package:flutter/services.dart';

final class const MacPilotLimits(final EventChannel _channel)
    implements PilotLimits {
  @override
  Stream<PilotFreedom> get freedom => _channel.receiveBroadcastStream().map(
    (name) => PilotFreedom.values.byName(name as String),
  );
}
