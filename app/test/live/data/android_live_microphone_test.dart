import 'dart:async';

import 'package:apollo/live/data/android_live_microphone.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/shared/microphone.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AndroidLiveMicrophone', () {
    const channel = MethodChannel('apollo/live-microphone');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late Microphone microphone;
    late AndroidLiveMicrophone live;
    late List<String> calls;
    late List<LiveMicrophoneEvent> events;
    late Future<void> Function() pausePlayback;

    void answerStart(FutureOr<String?> Function() answer) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return call.method == 'start' ? await answer() : null;
      });
    }

    Future<void> send(String method, [Object? arguments]) =>
        messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall(method, arguments)),
          null,
        );

    Future<StreamSubscription<LiveMicrophoneEvent>> hold() async {
      final subscription = live
          .hold(listensThroughout: false)
          .listen(events.add);
      await pumpEventQueue();
      return subscription;
    }

    setUp(() {
      calls = [];
      events = [];
      microphone = Microphone();
      live = AndroidLiveMicrophone(
        channel,
        microphone,
        pausePlayback: () {
          calls.add('pause');
          return pausePlayback();
        },
      );
      pausePlayback = () async {};
      answerStart(() => null);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      addTearDown(() => channel.setMethodCallHandler(null));
    });

    test('should report everything that happens to the microphone', () async {
      await hold();
      await send('interrupted');
      await send('resumed');
      await send('hungUp');
      await pumpEventQueue();

      expect(events, const [
        LiveMicrophoneStarted(),
        LiveMicrophoneInterrupted(),
        LiveMicrophoneResumed(),
        LiveHangUpRequested(),
      ]);
    });

    test("should say when the headset's microphone is open", () async {
      answerStart(() => 'opening');
      await hold();
      final beforeItOpened = events.toList();
      await send('opened');
      await pumpEventQueue();

      expect(beforeItOpened, const [LiveMicrophoneOpening()]);
      expect(events, const [LiveMicrophoneOpening(), LiveMicrophoneStarted()]);
    });

    test('should refuse when the headset does not open', () async {
      answerStart(() => 'opening');
      final events = live.hold(listensThroughout: false).toList();
      await pumpEventQueue();
      await send('failed');

      expect(await events, const [
        LiveMicrophoneOpening(),
        LiveMicrophoneRefused(LiveMicrophoneRefusal.unavailable),
      ]);
      expect(calls, isNot(contains('stop')));
      expect(microphone.claim(MicrophoneUse.voiceMessage), isNotNull);
    });

    test('should tell Android whether to listen throughout', () async {
      final arguments = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'start') arguments.add(call.arguments);
        return null;
      });

      for (final listensThroughout in [true, false]) {
        final call = live
            .hold(listensThroughout: listensThroughout)
            .listen(null);
        await pumpEventQueue();
        await call.cancel();
      }

      expect(arguments, [true, false]);
    });

    for (final (answer, reason) in [
      ('permission', LiveMicrophoneRefusal.permission),
      ('call', LiveMicrophoneRefusal.call),
      ('unavailable', LiveMicrophoneRefusal.unavailable),
    ]) {
      test('should refuse with $reason when Android says $answer', () async {
        answerStart(() => answer);

        expect(await live.hold(listensThroughout: false).toList(), [
          LiveMicrophoneRefused(reason),
        ]);
        expect(microphone.claim(MicrophoneUse.voiceMessage), isNotNull);
      });
    }

    test('should refuse while a voice message is recording', () async {
      microphone.claim(MicrophoneUse.voiceMessage);

      expect(await live.hold(listensThroughout: false).toList(), const [
        LiveMicrophoneRefused(LiveMicrophoneRefusal.inUse),
      ]);
      expect(calls, isEmpty);
    });

    test('should block voice messages until it is cancelled', () async {
      final subscription = await hold();
      await send('hungUp');
      expect(microphone.claim(MicrophoneUse.voiceMessage), isNull);

      await subscription.cancel();

      expect(microphone.claim(MicrophoneUse.voiceMessage), isNotNull);
      expect(calls, ['pause', 'start', 'stop']);
    });

    test('should not start when cancelled while playback pauses', () async {
      final pausing = Completer<void>();
      pausePlayback = () => pausing.future;
      final subscription = await hold();

      await subscription.cancel();
      pausing.complete();
      await pumpEventQueue();

      expect(calls, isNot(contains('start')));
      expect(events, isEmpty);
      expect(microphone.claim(MicrophoneUse.voiceMessage), isNotNull);
    });

    test('should stop when cancelled while Android is starting it', () async {
      final starting = Completer<String?>();
      answerStart(() => starting.future);
      final subscription = await hold();

      await subscription.cancel();
      starting.complete(null);
      await pumpEventQueue();

      expect(calls, ['pause', 'start', 'stop']);
      expect(events, isEmpty);
      expect(microphone.claim(MicrophoneUse.voiceMessage), isNotNull);
    });
  });
}
