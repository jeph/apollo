import 'package:apollo/pilot/data/mac_pilot_limits.dart';
import 'package:apollo/pilot/domain/pilot_limits.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('should follow what Skydive may use on the Mac', () {
    const channel = EventChannel('apollo/pilot-freedom');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockStreamHandler(channel, null));
    final now = MockStreamHandler.inline(
      onListen: (_, events) =>
          ['use', 'leave', 'nothing'].forEach(events.success),
    );
    messenger.setMockStreamHandler(channel, now);

    expect(
      const MacPilotLimits(channel).freedom,
      emitsInOrder(PilotFreedom.values),
    );
  });
}
