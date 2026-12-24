import 'dart:async';

import 'package:apollo/live/data/voice_line.dart';

/// WebRTC measures the loudness of the last 100 milliseconds.
const _interval = Duration(milliseconds: 100);

/// Only measures while someone listens.
final class LevelMeter {
  new({required this._read, required this._startTimer});

  final Future<double> Function() _read;
  final Timer Function(Duration, void Function()) _startTimer;

  late final _levels = StreamController<double>.broadcast(
    onListen: _measureNext,
  );
  Timer? _timer;
  bool _isMeasuring = false;
  bool _isRunning = false;

  Stream<double> get levels => _levels.stream;

  void start() {
    _isRunning = true;
    _measureNext();
  }

  void stop() {
    _isRunning = false;
    _timer?.cancel();
    unawaited(_levels.close());
  }

  void _measureNext() {
    if (!_isRunning || !_levels.hasListener || _isMeasuring) return;
    if (_timer?.isActive ?? false) return;
    _timer = _startTimer(_interval, () => unawaited(_measure()));
  }

  Future<void> _measure() async {
    _isMeasuring = true;
    final level = await _readOrSilence();
    _isMeasuring = false;
    if (!_isRunning) return;
    _levels.add(level);
    _measureNext();
  }

  Future<double> _readOrSilence() async {
    try {
      return await _read();
    } on VoiceLineException {
      return 0;
    }
  }
}
