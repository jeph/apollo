import 'dart:async';

import 'package:apollo/live/data/desktop_live_microphone.dart';
import 'package:apollo/live/data/desktop_microphone.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/shared/microphone.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_audio_recorder.dart';

void main() {
  group('DesktopLiveMicrophone', () {
    late FakeRecorderSystem system;
    late Microphone microphone;
    late Future<void> Function() pausePlayback;
    late DesktopLiveMicrophone live;

    setUp(() {
      system = FakeRecorderSystem()..isAllowed = true;
      microphone = Microphone();
      pausePlayback = () async {};
      live = DesktopLiveMicrophone(
        DesktopMicrophone(system.createRecorder),
        microphone,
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
        LiveMicrophoneRefusal.unavailable,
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
