import 'dart:async';

import 'package:apollo/live/domain/spoken_text.dart';

/// Lets the voice know from time to time what Hermes is busy with. Most steps
/// are over before anyone could ask about them.
final class ProgressNotes {
  new({required this._startTimer, required this._onNote});

  static const _interval = Duration(seconds: 15);
  static const _maxLength = 120;

  final Timer Function(Duration, void Function()) _startTimer;
  final void Function(String text) _onNote;

  Timer? _timer;
  String? _current;
  String? _lastNoted;

  void show(String step) {
    final text = withoutAddresses(step);
    _current = text.length > _maxLength
        ? '${String.fromCharCodes(text.runes.take(_maxLength))}…'
        : text;
    _timer ??= _startTimer(_interval, _note);
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _lastNoted = null;
  }

  void _note() {
    _timer = null;
    final current = _current;
    if (current == null || current == _lastNoted) return;
    _lastNoted = current;
    _onNote('Hermes is still working: $current');
  }
}
