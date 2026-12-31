import 'dart:async';

import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/voice_call.dart';
import 'package:apollo/live/domain/voice_event.dart';

/// One call from start to end. Never hangs up by itself when `quietTime` is
/// null.
final class LiveCall({
  required final VoiceCall _voice,
  required final Duration? _quietTime,
  required final Timer Function(Duration, void Function()) _startTimer,
}) {
  final _states = StreamController<LiveState>.broadcast();
  final _events = StreamController<VoiceEvent>.broadcast();
  final _handedOver = <String>{};
  final _open = <String>{};
  LiveState _state = const LiveIdle();
  StreamSubscription<VoiceEvent>? _subscription;
  Timer? _quietTimer;
  Future<void> _microphoneFreed = Future.value();
  bool _isSilenced = false;
  bool _isMicrophoneOpen = true;
  bool _isReadyEarly = false;

  LiveState get state => _state;

  Stream<LiveState> get states => _states.stream;

  /// What the voice call reports, without a request handed over twice.
  Stream<VoiceEvent> get events => _events.stream;

  /// Without an open microphone the call only connects until
  /// [microphoneOpened].
  void start({bool isMicrophoneOpen = true}) {
    final current = _state;
    if (current is! LiveIdle) return;
    _isMicrophoneOpen = isMicrophoneOpen;
    final next = LiveOngoing(isMuted: current.isMuted);
    _become(next);
    if (!_hears(next)) unawaited(_voice.setMuted(muted: true));
    _subscription = _voice.start().listen(_onEvent);
  }

  Future<void> microphoneOpened() async {
    final current = _state;
    if (current is! LiveOngoing || _isMicrophoneOpen) return;
    _isMicrophoneOpen = true;
    await _voice.setMuted(muted: !_hears(current));
    if (_isReadyEarly) _onEvent(const CallReady());
  }

  bool _hears(LiveOngoing call) => call.hearsUser && _isMicrophoneOpen;

  /// Before [start], this decides whether the call starts muted.
  Future<void> setMuted({required bool muted}) async {
    switch (_state) {
      case LiveIdle():
        _become(LiveIdle(isMuted: muted));
      case final LiveOngoing current:
        await _setSound(current.copyWith(isMuted: muted));
      case LiveEnded():
        break;
    }
  }

  /// Nobody hears or is heard while on hold, whatever [setMuted] says.
  Future<void> setOnHold({required bool onHold}) async {
    final current = _state;
    if (current is! LiveOngoing) return;
    await _setSound(current.copyWith(isOnHold: onHold));
  }

  /// Keeps what the voice says from the user, who is still heard. The bubble
  /// doesn't show it as talking then.
  Future<void> setSilenced({required bool silenced}) async {
    final current = _state;
    if (current is! LiveOngoing) return;
    _isSilenced = silenced;
    if (silenced && current.phase == LivePhase.talking) {
      _become(current.copyWith(phase: LivePhase.listening));
    }
    await _setAudible(current);
  }

  Future<void> _setSound(LiveOngoing next) async {
    _become(next);
    await _voice.setMuted(muted: !_hears(next));
    await _setAudible(next);
  }

  Future<void> _setAudible(LiveOngoing next) =>
      _voice.setAudible(audible: !next.isOnHold && !_isSilenced);

  /// Completes when the microphone is free, whatever ended the call.
  Future<void> hangUp([CallEnd reason = const HungUp()]) {
    _end(reason);
    return _microphoneFreed;
  }

  /// For a request that the app makes for the user, until [requestFinished].
  void requestStarted(String id) {
    final current = _state;
    if (current is! LiveOngoing || !_open.add(id)) return;
    _become(current.copyWith(openRequests: _open.length));
  }

  void requestFinished(String id) {
    final current = _state;
    if (current is! LiveOngoing || !_open.remove(id)) return;
    _become(current.copyWith(openRequests: _open.length));
  }

  /// Whether the voice still has a result to tell. Set it before
  /// [requestFinished], so that the bubble goes straight from one to the other.
  /// Clear it no later than when the voice starts telling the result.
  void setResultNext({required bool isNext}) {
    final current = _state;
    if (current is! LiveOngoing) return;
    _become(current.copyWith(isResultNext: isNext));
  }

  /// The user does something in the call without talking.
  void noteActivity() => _restartQuietTimer();

  void _onEvent(VoiceEvent event) {
    final current = _state;
    if (current is! LiveOngoing) return;
    if (event is CallReady && !_isMicrophoneOpen) {
      _isReadyEarly = true;
      return;
    }
    if (event is VoiceActed) return _restartQuietTimer();
    if (event case RequestHandedOver(:final id)) {
      if (!_handedOver.add(id)) return;
      _open.add(id);
    }
    _events.add(event);
    _become(switch (event) {
      CallReady() when current.phase == LivePhase.starting => current.copyWith(
        phase: LivePhase.listening,
      ),
      VoiceStartedSpeaking() when !_isSilenced => current.copyWith(
        phase: LivePhase.talking,
      ),
      VoiceStoppedSpeaking() when current.phase == LivePhase.talking =>
        current.copyWith(phase: LivePhase.listening),
      UserStartedSpeaking() => current.copyWith(isUserSpeaking: true),
      UserStoppedSpeaking() => current.copyWith(isUserSpeaking: false),
      RequestHandedOver() => current.copyWith(openRequests: _open.length),
      CallEnded(:final reason) => LiveEnded(reason),
      CallReady() ||
      VoiceStartedSpeaking() ||
      VoiceStoppedSpeaking() ||
      UserSaid() ||
      VoiceSaid() ||
      VoiceActed() => current,
    });
  }

  void _end(CallEnd reason) {
    if (_state is LiveEnded) return;
    _become(LiveEnded(reason));
  }

  void _become(LiveState next) {
    final previous = _state;
    if (next == previous) return;
    _state = next;
    _states.add(next);
    _restartQuietTimer();
    if (next is! LiveEnded) return;
    unawaited(_states.close());
    unawaited(_events.close());
    if (previous is! LiveOngoing) return;
    unawaited(_subscription?.cancel());
    _microphoneFreed = _voice.hangUp()..ignore();
  }

  void _restartQuietTimer() {
    _quietTimer?.cancel();
    final current = _state;
    final quietTime = _quietTime;
    if (current is! LiveOngoing || !current.isQuiet || quietTime == null) {
      return;
    }
    _quietTimer = _startTimer(quietTime, () => _end(WentQuiet(quietTime)));
  }
}
