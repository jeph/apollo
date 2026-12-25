import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:apollo/chat/domain/voice_playback.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart' show MethodChannel;

/// Asking Android for audio focus would interrupt a Live call.
final voiceAudio = AudioContext(
  android: const AudioContextAndroid(
    contentType: AndroidContentType.speech,
    audioFocus: AndroidAudioFocus.none,
  ),
);

abstract base class _Playback({
  required final AudioPlayer Function() createPlayer,
}) implements VoicePlayback {
  _Track? _active;

  @override
  Future<void> pause() async {
    await _active?.pause();
  }

  Future<(AudioPlayer, Duration)> _prepare(Source source) async {
    final player = createPlayer();
    var ready = false;
    try {
      await player.setReleaseMode(ReleaseMode.stop);
      await player.setSource(source);
      final duration = await player.getDuration();
      if (duration == null || duration <= Duration.zero) {
        throw const FormatException('Invalid audio');
      }
      ready = true;
      return (player, duration);
    } finally {
      if (!ready) await player.dispose();
    }
  }
}

base class _Track(
  final _Playback owner,
  final AudioPlayer player,
  @override final Duration duration,
) implements VoiceTrack {
  bool _closed = false;

  @override
  List<double> get samples => const [];

  @override
  Stream<Duration> get positions => player.onPositionChanged;

  @override
  Stream<bool> get playing =>
      player.onPlayerStateChanged.map((state) => state == PlayerState.playing);

  @override
  Future<void> play() async {
    if (_closed) return;
    final previous = owner._active;
    owner._active = this;
    if (previous != null && previous != this) await previous.pause();
    if (!_closed && owner._active == this) await player.resume();
  }

  @override
  Future<void> pause() async {
    if (owner._active == this) owner._active = null;
    if (!_closed) await player.pause();
  }

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> close() async {
    _closed = true;
    if (owner._active == this) owner._active = null;
    await player.dispose();
  }
}

final class WindowsVoicePlayback({required super.createPlayer})
    extends _Playback {
  @override
  Future<VoiceTrack> open(Uint8List bytes) async {
    final (player, duration) = await _prepare(BytesSource(bytes));
    return _Track(this, player, duration);
  }
}

final class NativeVoicePlayback(
  final MethodChannel _channel, {
  required final Future<Directory> Function() temporaryDirectory,
  required super.createPlayer,
}) extends _Playback {
  late final Future<Directory> _cache = _emptyCache();

  Future<void> clearInterruptedPlayback() => _cache;

  Future<Directory> _emptyCache() async {
    final temporary = await temporaryDirectory();
    final cache = Directory.fromUri(temporary.uri.resolve('voice-playback/'));
    try {
      await cache.delete(recursive: true);
    } on FileSystemException {
      return cache;
    }
    return cache;
  }

  @override
  Future<VoiceTrack> open(Uint8List bytes) async {
    final cache = await _cache;
    await cache.create(recursive: true);
    final folder = await cache.createTemp();
    final file = File.fromUri(folder.uri.resolve('audio.m4a'));
    var ready = false;
    try {
      await file.writeAsBytes(bytes);
      final (player, duration) = await _prepare(DeviceFileSource(file.path));
      final samples = await _waveform(file.path, duration);
      ready = true;
      return _FileTrack(this, player, duration, folder, samples);
    } finally {
      if (!ready) await folder.delete(recursive: true);
    }
  }

  Future<List<double>> _waveform(String path, Duration duration) async {
    final levels = await _channel.invokeListMethod<double>('read', {
      'path': path,
      'bars': (duration.inMilliseconds / 350).round().clamp(7, 13),
    });
    return levels!;
  }
}

final class _FileTrack(
  super.owner,
  super.player,
  super.duration,
  final Directory folder,
  @override final List<double> samples,
) extends _Track {
  this {
    _completion = player.onPlayerComplete.listen(
      (_) => unawaited(seek(Duration.zero)),
    );
  }

  late final StreamSubscription<void> _completion;

  @override
  Future<void> close() async {
    await _completion.cancel();
    await super.close();
    await folder.delete(recursive: true);
  }
}
