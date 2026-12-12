import 'dart:typed_data';

abstract interface class VoicePlayback {
  Future<VoiceTrack> open(Uint8List bytes);
  Future<void> pause();
}

abstract interface class VoiceTrack {
  Duration get duration;
  List<double> get samples;
  Stream<Duration> get positions;
  Stream<bool> get playing;
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setSpeed(double speed);
  Future<void> setMuted({required bool muted});
  Future<void> close();
}
