import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:apollo/chat/data/native_voice_playback.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Player extends Fake implements AudioPlayer {
  new([this.duration = const Duration(seconds: 1)]);

  final Duration duration;
  final completions = StreamController<void>.broadcast();
  final seeks = <Duration>[];
  String? path;
  bool disposed = false;

  @override
  Stream<void> get onPlayerComplete => completions.stream;

  @override
  Future<void> setReleaseMode(ReleaseMode releaseMode) async {}

  @override
  Future<void> setSource(Source source) async =>
      path = (source as DeviceFileSource).path;

  @override
  Future<Duration?> getDuration() async => duration;

  @override
  Future<void> seek(Duration position) async => seeks.add(position);

  @override
  Future<void> dispose() async => disposed = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NativeVoicePlayback', () {
    const channel = MethodChannel('apollo/voice-waveform');
    late Directory temporary;
    late File leftover;
    late List<Object?> reads;

    setUp(() async {
      temporary = await Directory.systemTemp.createTemp('voice-playback-test-');
      addTearDown(() => temporary.delete(recursive: true));
      leftover = File('${temporary.path}/voice-playback/old/audio.m4a');
      await leftover.create(recursive: true);
      reads = [];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            ..setMockMethodCallHandler(channel, (call) async {
              reads.add(call.arguments);
              return Float64List.fromList([0, 0.5]);
            });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    });

    NativeVoicePlayback playbackWith(_Player player) => NativeVoicePlayback(
      channel,
      temporaryDirectory: () async => temporary,
      createPlayer: () => player,
    );

    test('should clear what an interrupted playback left behind', () async {
      await playbackWith(_Player()).clearInterruptedPlayback();

      expect(temporary.listSync(), isEmpty);
    });

    for (final (length, bars) in const [
      (Duration(milliseconds: 300), 7),
      (Duration(milliseconds: 3500), 10),
      (Duration(minutes: 10), 13),
    ]) {
      test('should show a recording of $length in $bars bars', () async {
        final player = _Player(length);

        final track = await playbackWith(player).open(Uint8List(1));

        expect(track.duration, length);
        expect(track.samples, [0, 0.5]);
        expect(reads, [
          {'path': player.path, 'bars': bars},
        ]);
        await track.close();
      });
    }

    test('should go back to the start at the end', () async {
      final player = _Player();
      final track = await playbackWith(player).open(Uint8List(1));

      player.completions.add(null);
      await pumpEventQueue();

      expect(player.seeks, [Duration.zero]);
      await track.close();
    });

    test('should leave nothing behind when the audio is invalid', () async {
      final player = _Player(Duration.zero);

      await expectLater(
        playbackWith(player).open(Uint8List(1)),
        throwsFormatException,
      );

      expect(player.disposed, isTrue);
      expect(File(player.path!).parent.existsSync(), isFalse);
    });

    test('should keep a voice message that opens while the old ones are still '
        'being cleared', () async {
      final directory = Completer<Directory>();
      final player = _Player();
      final playback = NativeVoicePlayback(
        channel,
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
      final playback = playbackWith(_Player());

      await playback.clearInterruptedPlayback();
      final track = await playback.open(Uint8List.fromList([1]));

      expect(leftover.existsSync(), isTrue);
      expect(track.duration, const Duration(seconds: 1));
      await track.close();
    }, testOn: '!windows');
  });
}
