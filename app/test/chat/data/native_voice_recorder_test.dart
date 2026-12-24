import 'dart:io';

import 'package:apollo/chat/data/native_voice_recorder.dart';
import 'package:apollo/chat/data/system_chat_clock.dart';
import 'package:apollo/chat/domain/voice_recorder.dart';
import 'package:apollo/shared/microphone.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record/record.dart';

void main() {
  group('NativeVoiceRecorder', () {
    late Microphone microphone;
    late _Recorder recorder;
    late bool headset;
    late NativeVoiceRecorder voice;

    setUp(() async {
      final folder = await Directory.systemTemp.createTemp('recorder-test-');
      addTearDown(() => folder.delete(recursive: true));
      microphone = Microphone();
      recorder = _Recorder();
      headset = true;
      voice = NativeVoiceRecorder(
        microphone: microphone,
        clock: const SystemChatClock(),
        temporaryDirectory: () async => folder,
        createRecorder: () => recorder,
        pausePlayback: () async {},
        managesBluetooth: () async => headset,
      );
    });

    test('should not touch the microphone while Live has it', () async {
      microphone.claim(MicrophoneUse.live);

      final result = await voice.start();

      expect(result, (recording: null, access: MicrophoneAccess.usedByLive));
      expect(recorder.starts, 0);
    });

    for (final (name, end) in [
      ('sent', (VoiceRecording recording) => recording.finish()),
      ('cancelled', (VoiceRecording recording) => recording.cancel()),
    ]) {
      test('should keep Live out until the recording is $name', () async {
        final result = await voice.start();
        expect(microphone.claim(MicrophoneUse.live), isNull);

        await end(result.recording!);

        expect(microphone.claim(MicrophoneUse.live), isNotNull);
      });
    }

    for (final uses in [true, false]) {
      test('should ask Android for a Bluetooth headset: $uses', () async {
        headset = uses;

        final result = await voice.start();
        addTearDown(result.recording!.cancel);

        expect(recorder.config!.androidConfig.manageBluetooth, uses);
      });
    }

    test('should let Live in after the microphone was denied', () async {
      recorder.allowed = false;

      final result = await voice.start();

      expect(result, (recording: null, access: MicrophoneAccess.denied));
      expect(microphone.claim(MicrophoneUse.live), isNotNull);
    });

    test('should let Live in after the recording failed to start', () async {
      recorder.failure = Exception('no microphone');

      await expectLater(voice.start(), throwsException);

      expect(microphone.claim(MicrophoneUse.live), isNotNull);
    });
  });
}

final class _Recorder extends Fake implements AudioRecorder {
  bool allowed = true;
  Exception? failure;
  int starts = 0;
  RecordConfig? config;
  late String _path;

  @override
  Future<bool> hasPermission({bool request = true}) async => allowed;

  @override
  Future<void> start(RecordConfig config, {required String path}) async {
    if (failure case final failure?) throw failure;
    starts++;
    this.config = config;
    _path = path;
    await File(path).writeAsBytes([1, 2, 3]);
  }

  @override
  Future<String?> stop() async => _path;

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}
