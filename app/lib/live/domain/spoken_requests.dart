import 'dart:async';

import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/live/domain/call_transcript.dart';
import 'package:apollo/live/domain/spoken_signal.dart';
import 'package:apollo/live/domain/voice_event.dart';

/// The voice starts to answer within a second of handing something over.
const _answerDelay = Duration(milliseconds: 1500);

typedef TakenRequest = ({
  SpokenRequest request,

  /// The voice has asked the user to show the screen for it.
  bool needsScreen,
});

typedef _HeldRequest = ({
  SpokenRequest request,
  Completer<TakenRequest?> decision,
  Timer giveUp,

  /// The turn the voice was in or had last. What follows in it is no answer.
  String? voiceTurnId,
});

/// Turns hand-offs into requests for Hermes. Only the voice's next words show
/// whether they were for the app instead.
final class SpokenRequests({
  required final Timer Function(Duration, void Function()) _startTimer,

  /// Gets what was handed over, unless the voice stopped without that.
  required final void Function(String? words) _onStop,

  /// Gets the user's question for [take], unless the voice hands it over by
  /// itself or has done so before.
  required final void Function(String? question) _onScreenNeeded,
  required final void Function() _onScreenLeft,
}) {
  final _transcript = CallTranscript();
  String? _voiceTurnId;
  bool _mayBecomeSignal = false;

  /// The app has done what the user said last, whatever is handed over for it.
  bool _isSettled = false;
  bool _needsScreen = false;
  _HeldRequest? _held;

  /// [isTellingNews] is whether the voice is telling something from Hermes,
  /// which could contain a signal. [screen] is null while the user neither
  /// shares the screen nor is asked to.
  void hear(
    VoiceEvent event, {
    required bool isTellingNews,
    required ScreenInCall? screen,
  }) {
    switch (event) {
      case UserSaid(:final turnId, :final text):
        _transcript.add(turnId: turnId, text: text, isUser: true);
      case VoiceSaid():
        _onVoiceSaid(
          event,
          isTellingNews ? const [] : possibleSignals(screen),
          isTellingNews: isTellingNews,
        );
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

  /// Null when it was for the app, or when it was taken before.
  Future<TakenRequest?> take(String handedOver) {
    if (_transcript.wasTaken(handedOver)) return Future.value();
    release();
    if (_isSettled && !_transcript.hasNewUserWords) return Future.value();
    _isSettled = _needsScreen;
    final request = _transcript.take(handedOver);
    if (_needsScreen) {
      _needsScreen = false;
      return Future.syncValue((request: request, needsScreen: true));
    }
    final decision = Completer<TakenRequest?>();
    _held = (
      request: request,
      decision: decision,
      giveUp: _startTimer(_answerDelay, () {
        if (!_mayBecomeSignal) release();
      }),
      voiceTurnId: _voiceTurnId,
    );
    return decision.future;
  }

  /// Waits no longer for what the voice says.
  void release() =>
      _decide((held) => (request: held.request, needsScreen: false));

  void _onVoiceSaid(
    VoiceSaid said,
    Iterable<SpokenSignal> possible, {
    required bool isTellingNews,
  }) {
    if (said.turnId != _voiceTurnId) {
      _voiceTurnId = said.turnId;
      _mayBecomeSignal = _transcript.isUserLast;
    }
    _transcript.add(
      turnId: said.turnId,
      text: said.text,
      isUser: false,
      isTellingNews: isTellingNews,
    );
    if (!possible.mayBecomeSignal(said.text)) _mayBecomeSignal = false;
    if (said.turn != VoiceTurn.ongoing) {
      final signal = _mayBecomeSignal && said.turn == VoiceTurn.finished
          ? possible.signalIn(said.text)
          : null;
      _mayBecomeSignal = false;
      if (signal != null) _follow(signal);
    }
    if (!_mayBecomeSignal && _held?.voiceTurnId != said.turnId) release();
  }

  void _follow(SpokenSignal signal) {
    switch (signal) {
      case SpokenSignal.stopHermes:
        _onStop(_held?.request.text);
        _settle();
      case SpokenSignal.seeScreen:
        _showScreen();
      case SpokenSignal.leaveScreen:
        _onScreenLeft();
        _settle();
    }
  }

  void _settle() {
    _isSettled = true;
    _transcript.drop();
    _decide((_) => null);
  }

  void _showScreen() {
    if (_held != null) {
      _isSettled = true;
      _decide((held) => (request: held.request, needsScreen: true));
      return;
    }
    final question = _transcript.lastUserWords;
    _needsScreen = question != null;
    _onScreenNeeded(question);
  }

  void _decide(TakenRequest? Function(_HeldRequest held) decide) {
    final held = _held;
    if (held == null) return;
    _held = null;
    held.giveUp.cancel();
    held.decision.complete(decide(held));
  }
}
