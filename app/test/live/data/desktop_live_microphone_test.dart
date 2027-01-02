import 'dart:async';

import 'package:apollo/live/data/desktop_live_microphone.dart';
import 'package:apollo/live/data/desktop_microphone.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/shared/microphone.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_audio_recorder.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const watch = EventChannel('apollo/live-microphone-watch');

  group('DesktopLiveMicrophone', () {
    late FakeRecorderSystem system;
    late Microphone microphone;
    late Future<void> Function() pausePlayback;
    late DesktopLiveMicrophone live;
    MockStreamHandlerEventSink? watching;
    late bool isFree;

    setUp(() {
      system = FakeRecorderSystem()..isAllowed = true;
      microphone = Microphone();
      pausePlayback = () async {};
      isFree = true;
      messenger.setMockStreamHandler(
        watch,
        MockStreamHandler.inline(
          onListen: (_, events) {
            watching = events;
            if (isFree) events.success('ready');
          },
          onCancel: (_) => watching = null,
        ),
      );
      live = DesktopLiveMicrophone(
        DesktopMicrophone(system.createRecorder),
        microphone,
        watch,
        pausePlayback: () => pausePlayback(),
      );
    });

    Stream<LiveMicrophoneEvent> hold() => live.hold(listensThroughout: false);

    Future<void> expectRefusal(LiveMicrophoneRefusal reason) async {
      expect(await hold().toList(), [LiveMicrophoneRefused(reason)]);
    }

    test('should keep voice messages out until it is cancelled', () async {
      final events = <LiveMicrophoneEvent>[];
      final subscription = hold().listen(events.add);
      await pumpEventQueue();
      expect(events, const [LiveMicrophoneStarted()]);
      expect(microphone.claim(MicrophoneUse.voiceMessage), isNull);

      await subscription.cancel();

      expect(microphone.claim(MicrophoneUse.voiceMessage), isNotNull);
      expect(system.openRecorders, 0);
    });

    test('should wait until the previous call has let go', () async {
      isFree = false;
      final events = <LiveMicrophoneEvent>[];
      final subscription = hold().listen(events.add);
      await pumpEventQueue();
      expect(events, isEmpty);

      watching!.success('ready');
      await pumpEventQueue();
      await subscription.cancel();

      expect(events, const [LiveMicrophoneStarted()]);
    });

    test('should refuse while a voice message is recording', () async {
      microphone.claim(MicrophoneUse.voiceMessage);

      await expectRefusal(LiveMicrophoneRefusal.inUse);
    });

    for (final (name, change, reason) in [
      (
        'without permission, and not ask',
        (FakeRecorderSystem system) => system.isAllowed = null,
        LiveMicrophoneRefusal.permission,
      ),
      (
        'on a computer without a microphone',
        (FakeRecorderSystem system) => system.devices = const [],
        LiveMicrophoneRefusal.missing,
      ),
      (
        'when the system fails',
        (FakeRecorderSystem system) =>
            system.failure = PlatformException(code: 'record'),
        LiveMicrophoneRefusal.unavailable,
      ),
    ]) {
      test('should refuse $name', () async {
        change(system);

        await expectRefusal(reason);

        expect(system.questions, 0);
        expect(microphone.claim(MicrophoneUse.voiceMessage), isNotNull);
      });
    }

    for (final (name, event, change, reason) in [
      (
        'the computer uses another device',
        'changed',
        (FakeRecorderSystem system) {},
        LiveMicrophoneRefusal.changed,
      ),
      (
        'the last microphone was unplugged',
        'changed',
        (FakeRecorderSystem system) => system.devices = const [],
        LiveMicrophoneRefusal.missing,
      ),
      (
        'nothing is heard and the last one is gone',
        'lost',
        (FakeRecorderSystem system) => system.devices = const [],
        LiveMicrophoneRefusal.missing,
      ),
      (
        'nothing is heard and there is still one',
        'lost',
        (FakeRecorderSystem system) {},
        LiveMicrophoneRefusal.unavailable,
      ),
      (
        'nothing is heard and the system fails too',
        'lost',
        (FakeRecorderSystem system) =>
            system.failure = PlatformException(code: 'record'),
        LiveMicrophoneRefusal.unavailable,
      ),
    ]) {
      test('should refuse during a call when $name', () async {
        final events = <LiveMicrophoneEvent>[];
        final subscription = hold().listen(events.add);
        await pumpEventQueue();

        change(system);
        watching!.success(event);
        await pumpEventQueue();
        await subscription.cancel();

        expect(events.last, LiveMicrophoneRefused(reason));
        expect(watching, isNull);
      });
    }

    test('should not start when cancelled while playback pauses', () async {
      final pausing = Completer<void>();
      pausePlayback = () => pausing.future;
      final events = <LiveMicrophoneEvent>[];
      final subscription = hold().listen(events.add);
      await pumpEventQueue();

      await subscription.cancel();
      pausing.complete();
      await pumpEventQueue();

      expect(events, isEmpty);
      expect(microphone.claim(MicrophoneUse.voiceMessage), isNotNull);
    });
  });
}
