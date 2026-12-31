import 'dart:async';

import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/live/domain/call_transcript.dart';
import 'package:apollo/live/domain/stop_signal.dart';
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
final class SpokenRequests({
  required final Timer Function(Duration, void Function()) _startTimer,

  /// Gets what was handed over, unless the voice stopped without that.
  required final void Function(String? words) _onStop,

  /// Whether the chat shows what is said.
  required final bool _isTranscribed,
}) {
  late final _transcript = CallTranscript(isForChat: _isTranscribed);
  String? _voiceTurnId;
  bool _mayBecomeStop = false;

  /// Hermes was stopped for what the user said last, whatever is handed over
  /// for it.
  bool _isSettled = false;
  _HeldRequest? _held;

  /// [isTellingNews] is whether the voice is telling something from Hermes,
  /// which could contain the signal to stop.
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

  /// What was said since the last request that [take] has decided on.
  List<SpokenLine> get rest => [...?_held?.request.lines, ..._transcript.rest];

  /// Leaves a request alone that [take] hasn't decided on yet.
  SpokenBefore takeRest() => _transcript.takeRest();

  /// Null when it only was to stop Hermes, or when it was taken before.
  Future<SpokenRequest?> take(String handedOver) {
    if (_transcript.wasTaken(handedOver)) return Future.value();
    release();
    if (_isSettled && !_transcript.hasNewUserWords) return Future.value();
    _isSettled = false;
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
    _transcript.add(
      turnId: said.turnId,
      text: said.text,
      isUser: false,
      isTellingNews: isTellingNews,
    );
    if (isTellingNews || !mayBecomeStopSignal(said.text)) {
      _mayBecomeStop = false;
    }
    if (said.turn != VoiceTurn.ongoing) {
      final isStop =
          _mayBecomeStop &&
          said.turn == VoiceTurn.finished &&
          isStopSignal(said.text);
      _mayBecomeStop = false;
      if (isStop) _stop();
    }
    if (!_mayBecomeStop && _held?.voiceTurnId != said.turnId) release();
  }

  void _stop() {
    _onStop(_held?.request.text);
    _isSettled = true;
    _transcript.drop();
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
