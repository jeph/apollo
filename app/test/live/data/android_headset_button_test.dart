import 'package:apollo/live/data/android_headset_button.dart';
import 'package:apollo/live/domain/headset_button.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AndroidHeadsetButton', () {
    const channel = MethodChannel('apollo/headset');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late List<(String, Object?)> calls;
    late AndroidHeadsetButton headset;

    void answer(Object? Function(MethodCall call) answer) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add((call.method, call.arguments));
        return answer(call);
      });
    }

    Future<void> send(String method) => messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall(method)),
      null,
    );

    setUp(() {
      calls = [];
      headset = AndroidHeadsetButton(channel);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      addTearDown(() => channel.setMethodCallHandler(null));
    });

    for (final (missed, expected) in [
      (
        true,
        [HeadsetEvent.pressed, HeadsetEvent.released, HeadsetEvent.pressed],
      ),
      (false, [HeadsetEvent.released, HeadsetEvent.pressed]),
    ]) {
      test('should report presses, with an earlier one: $missed', () async {
        answer((_) => missed);
        final events = <HeadsetEvent>[];
        final subscription = headset.events.listen(events.add);
        addTearDown(subscription.cancel);
        await pumpEventQueue();

        await send('released');
        await send('pressed');

        expect(events, expected);
      });
    }

    test('should tell Android how the call ended', () async {
      answer((_) => null);

      await headset.playListening();
      await headset.close(hasFailed: true);

      expect(calls, [('playListening', null), ('close', true)]);
    });

    test('should return the settings after each change', () async {
      answer((_) => {'isOn': true, 'worksLocked': false});

      final settings = [
        await headset.load(),
        await headset.turnOn(),
        await headset.turnOff(),
        await headset.setWorksLocked(worksLocked: true),
      ];

      expect(settings, List.filled(4, (isOn: true, worksLocked: false)));
      expect(calls, [
        ('settings', null),
        ('turnOn', null),
        ('turnOff', null),
        ('setWorksLocked', true),
      ]);
    });

    test('should fail when Android refuses', () async {
      answer((_) => throw PlatformException(code: 'unavailable'));

      await expectLater(headset.turnOn(), throwsA(HeadsetFailure.failed));
    });
  });
}
