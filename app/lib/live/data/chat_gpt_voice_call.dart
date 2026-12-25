import 'dart:async';

import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/live/data/chat_gpt_commands.dart';
import 'package:apollo/live/data/chat_gpt_events.dart';
import 'package:apollo/live/data/voice_line.dart';
import 'package:apollo/live/data/voice_texts.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/screen_report.dart';
import 'package:apollo/live/domain/telling.dart';
import 'package:apollo/live/domain/voice_call.dart';
import 'package:apollo/live/domain/voice_event.dart';

/// Without the microphone permission, WebRTC may never answer.
const _longestOpening = Duration(seconds: 5);

/// Covers starting as well as finding the way back after a change of network.
/// WebRTC takes a few seconds more to notice that the connection is gone.
const _longestWithoutConnection = Duration(seconds: 15);

/// OpenAI confirmed the end of real calls within half a second.
const _longestGoodbye = Duration(seconds: 1);

final class ChatGptVoiceCall implements VoiceCall {
  new({
    required this._openLine,
    required this._starter,
    required this._startTimer,
    required this._log,
    this._voice,
  });

  final Future<VoiceLine> Function() _openLine;
  final CallStarter _starter;
  final String? _voice;
  final Timer Function(Duration, void Function()) _startTimer;
  final AppLogger _log;

  late final _events = StreamController<VoiceEvent>(
    onListen: () => unawaited(_connect()),
  );
  late final _chatGpt = ChatGptEvents(
    emit: _onEvent,
    onTextAccepted: _texts.onAccepted,
    onTooManyTokens: _texts.onTooManyTokens,
    startTimer: _startTimer,
    log: _log,
  );
  late final _texts = VoiceTexts((message) => unawaited(_send(message)));
  final _microphoneLevels = StreamController<double>.broadcast();
  final _voiceLevels = StreamController<double>.broadcast();
  final _ended = Completer<void>();

  Future<VoiceLine>? _opening;
  VoiceLine? _line;
  StreamSubscription<LineEvent>? _lineEvents;
  StreamSubscription<double>? _measuringMicrophone;
  StreamSubscription<double>? _measuringVoice;
  Timer? _withoutConnection;
  bool _isConnected = false;
  bool _isReady = false;
  bool _isMuted = false;
  bool _isAudible = true;
  Future<void> _microphoneFreed = Future.value();
  Future<void>? _hangingUp;

  @override
  Stream<VoiceEvent> start() => _events.stream;

  @override
  Stream<double> get microphoneLevel => _microphoneLevels.stream;

  @override
  Stream<double> get voiceLevel => _voiceLevels.stream;

  @override
  Future<void> setMuted({required bool muted}) async {
    if (_hasEnded) return;
    _isMuted = muted;
    await _line?.setMicrophoneOn(isOn: !muted);
  }

  @override
  Future<void> setAudible({required bool audible}) async {
    if (_hasEnded) return;
    _isAudible = audible;
    await _line?.setVoiceOn(isOn: audible);
  }

  @override
  Future<void> say(Telling telling) async {
    if (_canTalk) _texts.tell(telling);
  }

  @override
  Future<void> noteRest(Telling telling) async {
    if (_canTalk) _texts.noteRest(telling);
  }

  @override
  Future<void> note(String text) async {
    if (_canTalk) _texts.note(text);
  }

  @override
  Future<void> noteScreen(ScreenReport report) async {
    if (_canTalk) _texts.noteScreen(report);
  }

  @override
  Future<void> hangUp() => _hangingUp ??= _hangUp();

  Future<void> _hangUp() async {
    try {
      await _sayGoodbye();
    } on VoiceLineException catch (error) {
      _warn('Could not tell OpenAI about the hang-up', error);
    }
    _chatGpt.end(const HungUp());
    await _microphoneFreed;
  }

  Future<void> _sayGoodbye() async {
    final line = _line;
    if (line == null || !_isReady || !_isConnected || _hasEnded) return;
    final timer = _startTimer(
      _longestGoodbye,
      () => _chatGpt.end(const HungUp()),
    );
    try {
      await line.silence();
      await line.send(closeMessage);
      await _ended.future;
    } finally {
      timer.cancel();
    }
  }

  bool get _hasEnded => _ended.isCompleted;

  bool get _canTalk => _isReady && !_hasEnded;

  Future<void> _connect() async {
    if (_hasEnded) return;
    try {
      final line = await (_opening = _openInTime());
      if (_hasEnded) return;
      _line = line;
      _lineEvents = line.events.listen(_onLineEvent);
      await line.setMicrophoneOn(isOn: !_isMuted);
      await line.setVoiceOn(isOn: _isAudible);
      final offer = await line.offer();
      if (_hasEnded) return;
      final answer = await _starter.answer(offer, voice: _voice);
      if (_hasEnded) return;
      _watchConnection();
      await line.accept(answer);
    } on CallFailure catch (failure) {
      _chatGpt.end(failure);
    } on Exception catch (error) {
      if (_hasEnded) return;
      _warn('Could not start a Live call', error);
      _chatGpt.end(const CallUnavailable());
    }
  }

  Future<VoiceLine> _openInTime() {
    final opened = Completer<VoiceLine>();
    final timer = _startTimer(
      _longestOpening,
      () => opened.completeError(const VoiceLineException('open in time')),
    );
    Future<void> open() async {
      try {
        final line = await _openLine();
        if (opened.isCompleted) {
          await line.close();
          return;
        }
        opened.complete(line);
      } on Exception catch (error, stackTrace) {
        if (!opened.isCompleted) opened.completeError(error, stackTrace);
      } finally {
        timer.cancel();
      }
    }

    unawaited(open());
    return opened.future;
  }

  void _onLineEvent(LineEvent event) {
    switch (event) {
      case LineConnected():
        _isConnected = true;
        _watchConnection();
      case LineInterrupted():
        _isConnected = false;
        _watchConnection();
      case LineClosed():
        _endLost('The line to OpenAI closed');
      case LineMessage(:final text):
        _chatGpt.receive(text);
    }
  }

  void _watchConnection() {
    if (_isConnected && _isReady) {
      _withoutConnection?.cancel();
      _withoutConnection = null;
      return;
    }
    _withoutConnection ??= _startTimer(
      _longestWithoutConnection,
      () => _endLost('No working line to OpenAI in time'),
    );
  }

  /// Tells a line that never connected from one on which OpenAI stayed silent.
  void _endLost(String what) {
    if (_hangingUp != null) return _chatGpt.end(const HungUp());
    _log.warning(
      '$what (connected: $_isConnected, ready: $_isReady)',
      tag: liveLogTag,
    );
    _chatGpt.end(_isReady ? const ConnectionLost() : const CallUnavailable());
  }

  void _onEvent(VoiceEvent event) {
    _events.add(event);
    if (event is CallReady) {
      _isReady = true;
      _watchConnection();
      _measuringMicrophone ??= _line?.microphoneLevel.listen(
        (level) => _microphoneLevels.add(_isMuted ? 0 : level),
      );
      _measuringVoice ??= _line?.voiceLevel.listen(_voiceLevels.add);
    }
    if (event is! CallEnded) return;
    _ended.complete();
    _withoutConnection?.cancel();
    _microphoneFreed = _release()..ignore();
    unawaited(_events.close());
  }

  Future<void> _release() async {
    unawaited(_measuringMicrophone?.cancel());
    unawaited(_measuringVoice?.cancel());
    unawaited(_microphoneLevels.close());
    unawaited(_voiceLevels.close());
    unawaited(_lineEvents?.cancel());
    final VoiceLine? line;
    try {
      line = await _opening;
    } on Exception {
      return;
    }
    await line?.close();
  }

  Future<void> _send(String message) async {
    try {
      await _line?.send(message);
    } on VoiceLineException catch (error) {
      _warn('Could not send a message to OpenAI', error);
    }
  }

  void _warn(String message, Exception error) =>
      _log.warning(message, tag: liveLogTag, error: error);
}
