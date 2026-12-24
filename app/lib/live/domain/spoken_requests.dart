import 'dart:async';

import 'package:apollo/live/domain/call_transcript.dart';
import 'package:apollo/live/domain/stop_phrase.dart';
import 'package:apollo/live/domain/voice_event.dart';

/// The voice starts to answer within a second of handing something over.
const _answerDelay = Duration(milliseconds: 1500);

typedef _HeldRequest = ({
  SpokenRequest request,
  Completer<SpokenRequest?> decision,
  Timer giveUp,

  /// The turn the voice was in or had last. What follows in it is no answer.
  String? voiceTurnId,
});

/// Turns hand-offs into requests for Hermes. Only the voice's next words show
/// whether the user wanted Hermes to stop instead.
final class SpokenRequests {
  new({required this._startTimer, required this._onStop});

  final Timer Function(Duration, void Function()) _startTimer;

  /// Gets what was handed over, unless the voice stopped without that.
  final void Function(String? words) _onStop;

  final _transcript = CallTranscript();
  String? _voiceTurnId;
  bool _mayBecomeStop = false;
  bool _hasStopped = false;
  _HeldRequest? _held;

  /// [isTellingNews] is whether the voice is telling something from Hermes,
  /// which could contain the phrase.
  void hear(VoiceEvent event, {required bool isTellingNews}) {
    switch (event) {
      case UserSaid(:final turnId, :final text):
        _transcript.add(turnId: turnId, text: text, isUser: true);
      case VoiceSaid():
        _onVoiceSaid(event, isTellingNews: isTellingNews);
      case CallEnded():
        release();
      case _:
        break;
    }
  }

  void onQuestion() => _transcript.onQuestion();

  /// Null when it was for Hermes to stop.
  Future<SpokenRequest?> take(String handedOver) {
    release();
    if (_hasStopped && !_transcript.hasNewUserWords) return Future.value();
    _hasStopped = false;
    final decision = Completer<SpokenRequest?>();
    _held = (
      request: _transcript.take(handedOver),
      decision: decision,
      giveUp: _startTimer(_answerDelay, () {
        if (!_mayBecomeStop) release();
      }),
      voiceTurnId: _voiceTurnId,
    );
    return decision.future;
  }

  /// Waits no longer for what the voice says.
  void release() => _decide((held) => held.request);

  void _onVoiceSaid(VoiceSaid said, {required bool isTellingNews}) {
    if (said.turnId != _voiceTurnId) {
      _voiceTurnId = said.turnId;
      _mayBecomeStop = _transcript.isUserLast;
    }
    _transcript.add(turnId: said.turnId, text: said.text, isUser: false);
    if (isTellingNews || !mayBecomeStopPhrase(said.text)) {
      _mayBecomeStop = false;
    }
    if (said.turn != VoiceTurn.ongoing) {
      final isStop =
          _mayBecomeStop &&
          said.turn == VoiceTurn.finished &&
          isStopPhrase(said.text);
      _mayBecomeStop = false;
      if (isStop) _stop();
    }
    if (!_mayBecomeStop && _held?.voiceTurnId != said.turnId) release();
  }

  void _stop() {
    _hasStopped = true;
    _transcript.drop();
    _onStop(_held?.request.text);
    _decide((_) => null);
  }

  void _decide(SpokenRequest? Function(_HeldRequest held) decide) {
    final held = _held;
    if (held == null) return;
    _held = null;
    held.giveUp.cancel();
    held.decision.complete(decide(held));
  }
}
