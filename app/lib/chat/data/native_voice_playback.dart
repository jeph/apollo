import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:apollo/chat/domain/voice_playback.dart';
import 'package:audio_waveforms/audio_waveforms.dart';
import 'package:audioplayers/audioplayers.dart' as windows;
import 'package:flutter/services.dart' show PlatformException;

abstract base class _Playback implements VoicePlayback {
  _ExclusiveTrack? _active;

  @override
  Future<void> pause() async {
    await _active?.pause();
  }
}

abstract base class _ExclusiveTrack implements VoiceTrack {
  new(this.owner);

  final _Playback owner;
  bool _closed = false;

  @override
  Future<void> play() async {
    if (_closed) return;
    final previous = owner._active;
    owner._active = this;
    if (previous != null && previous != this) await previous.pause();
    if (!_closed && owner._active == this) await startPlayer();
  }

  @override
  Future<void> pause() async {
    if (owner._active == this) owner._active = null;
    if (!_closed) await pausePlayer();
  }

  @override
  Future<void> close() async {
    _closed = true;
    if (owner._active == this) owner._active = null;
    await disposePlayer();
  }

  Future<void> startPlayer();
  Future<void> pausePlayer();
  Future<void> disposePlayer();
}

final class WindowsVoicePlayback extends _Playback {
  new({required this.createPlayer});

  final windows.AudioPlayer Function() createPlayer;

  @override
  Future<VoiceTrack> open(Uint8List bytes) async {
    final player = createPlayer();
    var ready = false;
    try {
      await player.setReleaseMode(windows.ReleaseMode.stop);
      await player.setSourceBytes(bytes);
      final duration = await player.getDuration();
      if (duration == null || duration <= Duration.zero) {
        throw const FormatException('Invalid audio');
      }
      ready = true;
      return _WindowsTrack(this, player, duration);
    } finally {
      if (!ready) await player.dispose();
    }
  }
}

final class _WindowsTrack extends _ExclusiveTrack {
  new(super.owner, this.player, this.duration);

  final windows.AudioPlayer player;

  @override
  final Duration duration;

  @override
  List<double> get samples => const [];

  @override
  Stream<Duration> get positions => player.onPositionChanged;

  @override
  Stream<bool> get playing => player.onPlayerStateChanged.map(
    (state) => state == windows.PlayerState.playing,
  );

  @override
  Future<void> startPlayer() => player.resume();

  @override
  Future<void> pausePlayer() => player.pause();

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> setSpeed(double speed) => player.setPlaybackRate(speed);

  @override
  Future<void> setMuted({required bool muted}) =>
      player.setVolume(muted ? 0 : 1);

  @override
  Future<void> disposePlayer() => player.dispose();
}

final class NativeVoicePlayback extends _Playback {
  new({required Directory temporaryDirectory, required this.createPlayer})
    : _cache = Directory.fromUri(
        temporaryDirectory.uri.resolve('voice-playback/'),
      );

  final Directory _cache;
  final PlayerController Function() createPlayer;

  Future<void> clearInterruptedPlayback() async {
    try {
      await _cache.delete(recursive: true);
    } on PathNotFoundException {
      return;
    }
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

final class _Track extends _ExclusiveTrack {
  new(super.owner, this.player, this.folder, this.samples) {
    _completion = player.onCompletion.listen(
      (_) => unawaited(seek(Duration.zero)),
    );
  }

  final PlayerController player;
  final Directory folder;
  late final StreamSubscription<void> _completion;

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
  Future<void> startPlayer() async {
    try {
      await player.startPlayer();
    } on String catch (error) {
      throw FileSystemException(error);
    }
  }

  @override
  Future<void> pausePlayer() async {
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
  Future<void> disposePlayer() async {
    await _completion.cancel();
    player.dispose();
    await folder.delete(recursive: true);
  }
}
