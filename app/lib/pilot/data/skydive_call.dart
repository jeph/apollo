import 'dart:async';
import 'dart:convert';

import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/call_kind.dart';
import 'package:apollo/live/domain/telling.dart';
import 'package:apollo/live/domain/voice_call.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:apollo/pilot/data/skydive_commands.dart';
import 'package:apollo/pilot/domain/pilot_device.dart';
import 'package:apollo/pilot/domain/pilot_starter.dart';

const pilotLogTag = 'pilot';

/// The user reads the system's question about sharing the screen meanwhile.
const _longestOpening = Duration(minutes: 1);

/// Covers starting as well as finding the way back after a change of network.
const _longestWithoutConnection = Duration(seconds: 15);

const _handedOver =
    'Hermes is working on it. Its answer will arrive as a message that starts '
    'with "Hermes answered".';
const _nothingAsked =
    'The request was empty, so Hermes got nothing. Say in it what Hermes '
    'should do.';

/// Skydive never speaks. What it writes on the screen counts as said, so that
/// the app knows when it has told the user Hermes's news. The chat leaves it
/// out on purpose, see [CallKind.isTranscribed].
final class SkydiveCall({
  required final PilotDevice _device,
  required final PilotStarter _starter,

  /// Returns a new UUID each time.
  required final String Function() _newId,
  required final Timer Function(Duration, void Function()) _startTimer,
  required final AppLogger _log,

  /// Counts from the moment OpenAI is asked. Null for no limit.
  final Duration? _timeLimit,
}) implements VoiceCall {
  late final _events = StreamController<VoiceEvent>(
    onListen: () => unawaited(_connect()),
  );
  final _microphoneLevels = StreamController<double>.broadcast();

  StreamSubscription<PilotEvent>? _deviceEvents;
  Timer? _opening;
  Timer? _withoutConnection;
  Timer? _untilLimit;
  bool _isOpen = false;
  bool _isConnected = false;
  bool _isReady = false;
  bool _isShared = false;
  bool _isMuted = false;
  bool _hasEnded = false;
  Future<void> _deviceClosed = Future.value();

  @override
  Stream<VoiceEvent> start() => _events.stream;

  @override
  Stream<double> get microphoneLevel => _microphoneLevels.stream;

  @override
  Stream<double> get voiceLevel => const Stream.empty();

  @override
  Future<void> setMuted({required bool muted}) async {
    if (_hasEnded) return;
    _isMuted = muted;
    if (muted) _microphoneLevels.add(0);
    if (_isOpen) await _device.setMuted(muted: muted);
  }

  @override
  Future<void> setAudible({required bool audible}) async {}

  @override
  Future<void> say(Telling telling) => _tell(textToShow(telling));

  @override
  Future<void> note(String text) => _tell(noteText(text));

  @override
  Future<void> noteTyped(String text) => _tell(typedText(text));

  @override
  Future<void> hangUp() {
    _end(const HungUp());
    return _deviceClosed;
  }

  bool get _canTalk => _isReady && _isShared && !_hasEnded;

  Future<void> _connect() async {
    if (_hasEnded) return;
    _deviceEvents = _device.events.listen(_onDeviceEvent);
    _opening = _startTimer(
      _longestOpening,
      () => _end(const ScreenNotShared()),
    );
    try {
      final offer = await _device.open();
      if (_hasEnded) return;
      _isOpen = true;
      await _device.setMuted(muted: _isMuted);
      if (_timeLimit case final limit?) {
        _untilLimit = _startTimer(limit, _onLimit);
      }
      final answer = await _starter.answer(offer);
      if (_hasEnded) return;
      _watchConnection();
      await _device.accept(answer);
    } on CallFailure catch (failure) {
      _end(failure);
    } on Exception catch (error) {
      if (_hasEnded) return;
      _warn('Could not start a Pilot call', error);
      _end(switch (error) {
        PilotDeviceFailure.controlOff => const DeviceControlOff(),
        _ => const CallUnavailable(),
      });
    }
  }

  void _onDeviceEvent(PilotEvent event) {
    switch (event) {
      case PilotShared():
        _isShared = true;
        _opening?.cancel();
        _begin();
      case PilotRefused():
        _end(const ScreenNotShared());
      case PilotUnshared():
        _end(const ScreenSharingStopped());
      case PilotDisplayChanged():
        _end(const DisplayChanged());
      case PilotControlLost():
        _end(const DeviceControlOff());
      case PilotConnected():
        _isConnected = true;
        _watchConnection();
      case PilotInterrupted():
        _isConnected = false;
        _watchConnection();
      case PilotClosed():
        _endLost('The connection to OpenAI closed');
      case PilotMessage(:final text):
        _receive(text);
      case PilotSaid(:final text):
        _onSaid(text.trim());
      case PilotActed():
        if (_canTalk) _events.add(const VoiceActed());
      case PilotLevel(:final level):
        if (_canTalk) _microphoneLevels.add(_isMuted ? 0 : level);
      case PilotStopped():
        _end(const HungUp());
    }
  }

  void _onSaid(String text) {
    if (!_canTalk || text.isEmpty) return;
    _events
      ..add(const VoiceStartedSpeaking())
      ..add(VoiceSaid(turnId: _newId(), text: text, turn: VoiceTurn.finished))
      ..add(const VoiceStoppedSpeaking());
  }

  void _receive(String message) {
    final Object? decoded;
    try {
      decoded = jsonDecode(message);
    } on FormatException {
      _warn('Skipped a message from OpenAI that is not JSON');
      return;
    }
    switch (decoded) {
      case {'type': 'session.created'}:
        _onReady();
      case {
        'type': 'tool.call',
        'name': 'ask_hermes',
        'call_id': final String id,
        'arguments': final Object? arguments,
      }:
        _onAsked(id, arguments);
      case {'type': 'session.closed'}:
        _onClosed(decoded['reason']);
      case {'type': 'error', 'error': {'code': final Object? code}}:
        _warn('OpenAI reported an error: $code');
    }
  }

  void _onReady() {
    if (_isReady) return;
    _isReady = true;
    _watchConnection();
    _begin();
  }

  void _begin() {
    if (_canTalk) _events.add(const CallReady());
  }

  void _onAsked(String callId, Object? arguments) {
    final request = switch (arguments) {
      {'request': final String request} => request.trim(),
      _ => '',
    };
    final isRequest = request.isNotEmpty;
    unawaited(
      _send(
        toolResultMessage(
          callId,
          eventId: _newId(),
          hasSucceeded: isRequest,
          output: isRequest ? _handedOver : _nothingAsked,
        ),
      ),
    );
    if (isRequest) _events.add(RequestHandedOver(id: callId, text: request));
  }

  void _onClosed(Object? reason) {
    switch (reason) {
      case 'client_closed':
        _end(const HungUp());
      case 'expired':
        _end(const TimeLimitReached());
      case _:
        _endLost('OpenAI ended the call: $reason');
    }
  }

  void _onLimit() {
    _warn('Ended Pilot after the time limit of this build');
    _end(const TimeLimitReached());
  }

  void _watchConnection() {
    if (_isConnected && _isReady) {
      _withoutConnection?.cancel();
      _withoutConnection = null;
      return;
    }
    _withoutConnection ??= _startTimer(
      _longestWithoutConnection,
      () => _endLost('No working connection to OpenAI in time'),
    );
  }

  /// Tells a connection that never came up from one on which OpenAI stayed
  /// silent.
  void _endLost(String what) {
    _warn('$what (connected: $_isConnected, ready: $_isReady)');
    _end(_isReady ? const ConnectionLost() : const CallUnavailable());
  }

  void _end(CallEnd reason) {
    if (_hasEnded) return;
    _hasEnded = true;
    _opening?.cancel();
    _withoutConnection?.cancel();
    _untilLimit?.cancel();
    unawaited(_deviceEvents?.cancel());
    unawaited(_microphoneLevels.close());
    _events.add(CallEnded(reason));
    unawaited(_events.close());
    _deviceClosed = _device.close()..ignore();
  }

  Future<void> _tell(String text) async {
    if (!_canTalk) return;
    await _send(textMessage(text, eventId: _newId(), submissionId: _newId()));
  }

  Future<void> _send(String message) async {
    try {
      await _device.send(message);
    } on PilotDeviceFailure catch (error) {
      _warn('Could not send a message to OpenAI', error);
    }
  }

  void _warn(String message, [Exception? error]) =>
      _log.warning(message, tag: pilotLogTag, error: error);
}
