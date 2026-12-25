import 'dart:async';

import 'package:apollo/live/domain/delivery_rules.dart';
import 'package:apollo/live/domain/voice_event.dart';

/// Finds the moments when nobody talks. The end of the user's turn is only
/// reported when the voice next speaks, so this goes by sounds and words.
final class ConversationPause {
  new({required this._startTimer});

  final Timer Function(Duration, void Function()) _startTimer;

  Duration _length = Duration.zero;
  void Function()? _onPause;
  Timer? _timer;
  Timer? _wordsTimer;
  bool _isVoiceTalking = false;
  bool _isUserUnanswered = false;
  bool _hasSoundSinceWords = false;
  bool _isMicrophoneNoisy = false;

  bool get isVoiceTalking => _isVoiceTalking;

  /// Calls `onPause` once nobody has talked for `length`, counted from now.
  /// Replaces what was waited for before.
  void waitFor(Duration length, void Function() onPause) {
    _length = length;
    _onPause = onPause;
    _restart();
  }

  void stopWaiting() {
    _onPause = null;
    _timer?.cancel();
  }

  void dispose() {
    stopWaiting();
    _wordsTimer?.cancel();
  }

  void hear(VoiceEvent event) {
    switch (event) {
      case VoiceStartedSpeaking():
        _isVoiceTalking = true;
        _isUserUnanswered = false;
        _restart();
      case VoiceStoppedSpeaking():
        _isVoiceTalking = false;
        _restart();
      case UserStartedSpeaking() || UserSaid(isFinal: false):
        _hasSoundSinceWords = false;
        _isMicrophoneNoisy = false;
        _expectWords();
        _onUserSound();
      case _:
    }
  }

  void hearMicrophone(double level) {
    if (level < DeliveryRules.soundLevel || _isMicrophoneNoisy) return;
    _hasSoundSinceWords = true;
    if (_wordsTimer == null) _expectWords();
    _onUserSound();
  }

  void _onUserSound() {
    _isUserUnanswered = !_isVoiceTalking;
    _restart();
  }

  void _expectWords() {
    _wordsTimer?.cancel();
    _wordsTimer = _startTimer(
      DeliveryRules.longestSoundWithoutWords,
      _onNoWords,
    );
  }

  void _onNoWords() {
    _wordsTimer = null;
    _isUserUnanswered = false;
    if (!_hasSoundSinceWords) return;
    _isMicrophoneNoisy = true;
    _restart();
  }

  void _restart() {
    _timer?.cancel();
    if (_onPause == null || _isVoiceTalking) return;
    final isAnswerLikely =
        _isUserUnanswered && _length < DeliveryRules.answerPause;
    _timer = _startTimer(
      isAnswerLikely ? DeliveryRules.answerPause : _length,
      () {
        final onPause = _onPause;
        _onPause = null;
        onPause?.call();
      },
    );
  }
}
