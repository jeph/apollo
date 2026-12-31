import 'package:apollo/pilot/data/method_channel_pilot_phone.dart';
import 'package:apollo/pilot/domain/pilot_phone.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MethodChannelPilotPhone', () {
    const channel = MethodChannel('apollo/pilot');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late List<(String, Object?)> calls;
    late MethodChannelPilotPhone phone;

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
      phone = MethodChannelPilotPhone(
        channel,
        prepareWebRtc: () async => calls.add(('prepareWebRtc', null)),
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      addTearDown(() => channel.setMethodCallHandler(null));
    });

    test('should open with the size of the video', () async {
      answer(() => {'sdp': 'the offer', 'width': 720, 'height': 1600});

      expect(await phone.open(), (sdp: 'the offer', width: 720, height: 1600));
      expect(calls, [('prepareWebRtc', null), ('open', null)]);
    });

    test('should pass every command on', () async {
      answer(() => null);

      await phone.accept('the answer');
      await phone.send('{"type":"x"}');
      await phone.setMuted(muted: true);
      await phone.close();

      expect(calls, [
        ('accept', 'the answer'),
        ('send', '{"type":"x"}'),
        ('setMuted', true),
        ('close', null),
      ]);
    });

    for (final (code, failure) in [
      ('controlOff', PilotPhoneFailure.controlOff),
      ('unavailable', PilotPhoneFailure.unavailable),
      ('somethingNew', PilotPhoneFailure.unavailable),
    ]) {
      test('should fail with ${failure.name} for $code', () async {
        answer(() => throw PlatformException(code: code));

        await expectLater(phone.open(), throwsA(failure));
      });
    }

    test('should report what happens on the phone', () async {
      final events = <PilotEvent>[];
      final subscription = phone.events.listen(events.add);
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
        PilotClosed(),
      ]);
    });
  });
}
