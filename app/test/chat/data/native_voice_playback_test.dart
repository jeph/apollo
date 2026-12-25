import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:apollo/chat/data/native_voice_playback.dart';
import 'package:audio_waveforms/audio_waveforms.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Player extends Fake implements PlayerController {
  String? path;

  @override
  int get maxDuration => 1000;

  @override
  WaveformExtractionController get waveformExtraction => _Waveform();

  @override
  Stream<void> get onCompletion => const Stream.empty();

  @override
  Future<void> preparePlayer({
    required String path,
    double? volume,
    bool shouldExtractWaveform = true,
    int? noOfSamples,
    int? noOfSamplesPerSecond,
  }) async => this.path = path;

  @override
  Future<void> setFinishMode({FinishMode finishMode = FinishMode.stop}) async {}

  @override
  void dispose() {}
}

final class _Waveform extends Fake implements WaveformExtractionController {
  @override
  Future<List<double>> extractWaveformData({
    required String path,
    int? noOfSamples,
    int? noOfSamplesPerSecond,
  }) async => const [];
}

void main() {
  group('NativeVoicePlayback', () {
    late Directory temporary;
    late File leftover;

    setUp(() async {
      temporary = await Directory.systemTemp.createTemp('voice-playback-test-');
      addTearDown(() => temporary.delete(recursive: true));
      leftover = File('${temporary.path}/voice-playback/old/audio.m4a');
      await leftover.create(recursive: true);
    });

    test('should clear what an interrupted playback left behind', () async {
      await NativeVoicePlayback(
        temporaryDirectory: () async => temporary,
        createPlayer: _Player.new,
      ).clearInterruptedPlayback();

      expect(temporary.listSync(), isEmpty);
    });

    test('should keep a voice message that opens while the old ones are still '
        'being cleared', () async {
      final directory = Completer<Directory>();
      final player = _Player();
      final playback = NativeVoicePlayback(
        temporaryDirectory: () => directory.future,
        createPlayer: () => player,
      );
      final cleared = playback.clearInterruptedPlayback();
      final opening = playback.open(Uint8List.fromList([1, 2, 3]));

      directory.complete(temporary);
      final track = await opening;
      await cleared;

      expect(File(player.path!).readAsBytesSync(), [1, 2, 3]);
      expect(leftover.existsSync(), isFalse);
      await track.close();
      expect(File(player.path!).existsSync(), isFalse);
    });

    test('should open a voice message when the old ones cannot be '
        'cleared', () async {
      final locked = leftover.parent.path;
      await Process.run('chmod', ['500', locked]);
      addTearDown(() => Process.run('chmod', ['700', locked]));
      final playback = NativeVoicePlayback(
        temporaryDirectory: () async => temporary,
        createPlayer: _Player.new,
      );

      await playback.clearInterruptedPlayback();
      final track = await playback.open(Uint8List.fromList([1]));

      expect(leftover.existsSync(), isTrue);
      expect(track.duration, const Duration(seconds: 1));
      await track.close();
    }, testOn: '!windows');
  });
}
