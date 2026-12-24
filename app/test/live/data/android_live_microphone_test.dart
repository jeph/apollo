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
      final subscription = live.hold().listen(events.add);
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
      await send('interrupted', 'brief');
      await send('resumed');
      await send('interrupted', 'lasting');
      await send('hungUp');
      await pumpEventQueue();

      expect(events, const [
        LiveMicrophoneStarted(),
        LiveMicrophoneInterrupted(LiveInterruption.brief),
        LiveMicrophoneResumed(),
        LiveMicrophoneInterrupted(LiveInterruption.lasting),
        LiveHangUpRequested(),
      ]);
    });

    for (final (answer, reason) in [
      ('permission', LiveMicrophoneRefusal.permission),
      ('background', LiveMicrophoneRefusal.background),
      ('call', LiveMicrophoneRefusal.call),
      ('something new', LiveMicrophoneRefusal.unavailable),
    ]) {
      test('should refuse with $reason when Android says $answer', () async {
        answerStart(() => answer);

        expect(await live.hold().toList(), [LiveMicrophoneRefused(reason)]);
        expect(microphone.claim(MicrophoneUse.voiceMessage), isNotNull);
      });
    }

    test('should refuse on phones that have no Live', () async {
      messenger.setMockMethodCallHandler(channel, null);

      expect(await live.hold().toList(), const [
        LiveMicrophoneRefused(LiveMicrophoneRefusal.unavailable),
      ]);
    });

    test('should refuse while a voice message is recording', () async {
      microphone.claim(MicrophoneUse.voiceMessage);

      expect(await live.hold().toList(), const [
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
