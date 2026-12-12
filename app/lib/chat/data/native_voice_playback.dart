import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:apollo/chat/domain/voice_playback.dart';
import 'package:audio_waveforms/audio_waveforms.dart';
import 'package:flutter/services.dart' show PlatformException;

final class NativeVoicePlayback implements VoicePlayback {
  new({required Directory temporaryDirectory, required this.createPlayer})
    : _cache = Directory.fromUri(
        temporaryDirectory.uri.resolve('voice-playback/'),
      );

  final Directory _cache;
  final PlayerController Function() createPlayer;
  _Track? _active;

  Future<void> clearInterruptedPlayback() async {
    try {
      await _cache.delete(recursive: true);
    } on PathNotFoundException {
      return;
    }
  }

  @override
  Future<void> pause() async {
    await _active?.pause();
  }

  @override
  Future<VoiceTrack> open(Uint8List bytes) async {
    await _cache.create(recursive: true);
    final folder = await _cache.createTemp();
    final file = File.fromUri(folder.uri.resolve('audio.m4a'));
    final player = createPlayer();
    var ready = false;
    try {
      await file.writeAsBytes(bytes);
      await player.preparePlayer(path: file.path, shouldExtractWaveform: false);
      if (player.maxDuration <= 0) throw const FormatException('Invalid audio');
      await player.setFinishMode(finishMode: FinishMode.pause);
      final samples = await _waveform(player, file.path);
      ready = true;
      return _Track(this, player, folder, samples);
    } on String catch (error) {
      throw FormatException(error);
    } finally {
      if (!ready) {
        player.dispose();
        await folder.delete(recursive: true);
      }
    }
  }
}

Future<List<double>> _waveform(PlayerController player, String path) async {
  try {
    return await player.waveformExtraction.extractWaveformData(
      path: path,
      noOfSamples: (player.maxDuration / 350).round().clamp(7, 13),
    );
  } on PlatformException {
    return const [];
  }
}

final class _Track implements VoiceTrack {
  new(this.owner, this.player, this.folder, this.samples) {
    _completion = player.onCompletion.listen(
      (_) => unawaited(seek(Duration.zero)),
    );
  }

  final NativeVoicePlayback owner;
  final PlayerController player;
  final Directory folder;
  late final StreamSubscription<void> _completion;
  bool _closed = false;

  @override
  final List<double> samples;

  @override
  Duration get duration => Duration(milliseconds: player.maxDuration);

  @override
  Stream<Duration> get positions =>
      player.onCurrentDurationChanged.map((ms) => Duration(milliseconds: ms));

  @override
  Stream<bool> get playing =>
      player.onPlayerStateChanged.map((s) => s.isPlaying);

  @override
  Future<void> play() async {
    final previous = owner._active;
    owner._active = this;
    if (previous != null && previous != this) await previous.pause();
    if (_closed || owner._active != this) return;
    try {
      await player.startPlayer();
    } on String catch (error) {
      throw FileSystemException(error);
    }
  }

  @override
  Future<void> pause() async {
    if (owner._active == this) owner._active = null;
    if (player.playerState.isPlaying) await player.pausePlayer();
  }

  @override
  Future<void> seek(Duration position) =>
      player.seekTo(position.inMilliseconds);

  @override
  Future<void> setSpeed(double speed) async {
    if (!await player.setRate(speed)) {
      throw const FileSystemException('Speed unavailable');
    }
  }

  @override
  Future<void> setMuted({required bool muted}) async {
    if (!await player.setVolume(muted ? 0 : 1)) {
      throw const FileSystemException('Volume unavailable');
    }
  }

  @override
  Future<void> close() async {
    _closed = true;
    if (owner._active == this) owner._active = null;
    await _completion.cancel();
    player.dispose();
    await folder.delete(recursive: true);
  }
}
