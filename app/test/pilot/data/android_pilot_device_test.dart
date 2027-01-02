import 'package:apollo/pilot/data/android_pilot_device.dart';
import 'package:apollo/pilot/domain/pilot_device.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AndroidPilotDevice', () {
    const channel = MethodChannel('apollo/pilot');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late List<(String, Object?)> calls;
    late AndroidPilotDevice device;

    void answer(Object? Function() answer) =>
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add((call.method, call.arguments));
          return answer();
        });

    Future<void> android(String method, [Object? argument]) =>
        messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall(method, argument)),
          null,
        );

    setUp(() {
      calls = [];
      device = AndroidPilotDevice(
        channel,
        prepareWebRtc: () async => calls.add(('prepareWebRtc', null)),
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      addTearDown(() => channel.setMethodCallHandler(null));
    });

    test('should open with the size of the video', () async {
      answer(() => {'sdp': 'the offer', 'width': 720, 'height': 1600});

      expect(await device.open(), (sdp: 'the offer', width: 720, height: 1600));
      expect(calls, [('prepareWebRtc', null), ('open', null)]);
    });

    test('should pass every command on', () async {
      answer(() => null);

      await device.accept('the answer');
      await device.send('{"type":"x"}');
      await device.setMuted(muted: true);
      await device.close();

      expect(calls, [
        ('accept', 'the answer'),
        ('send', '{"type":"x"}'),
        ('setMuted', true),
        ('close', null),
      ]);
    });

    for (final (code, failure) in [
      ('controlOff', PilotDeviceFailure.controlOff),
      ('unavailable', PilotDeviceFailure.unavailable),
      ('somethingNew', PilotDeviceFailure.unavailable),
    ]) {
      test('should fail with ${failure.name} for $code', () async {
        answer(() => throw PlatformException(code: code));

        await expectLater(device.open(), throwsA(failure));
      });
    }

    test('should report what happens on the device', () async {
      final events = <PilotEvent>[];
      final subscription = device.events.listen(events.add);
      addTearDown(subscription.cancel);

      await android('shared');
      await android('refused');
      await android('connected');
      await android('interrupted');
      await android('message', '{"type":"session.created"}');
      await android('said', 'Done');
      await android('acted');
      await android('level', 0.5);
      await android('stopped');
      await android('controlOff');
      await android('closed');

      expect(events, const [
        PilotShared(),
        PilotRefused(),
        PilotConnected(),
        PilotInterrupted(),
        PilotMessage('{"type":"session.created"}'),
        PilotSaid('Done'),
        PilotActed(),
        PilotLevel(0.5),
        PilotStopped(),
        PilotControlLost(),
        PilotClosed(),
      ]);
    });
  });
}
