import 'dart:async';
import 'dart:convert';

import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/sentences.dart';
import 'package:apollo/live/domain/voice_event.dart';

const liveLogTag = 'live';

final _tooManyTokens = RegExp(r'must not exceed \d+ tokens');

const _usedTypes = {
  'input_transcript.added',
  'output_transcript.added',
  'turn.created',
  'turn.delta',
  'turn.done',
  'delegation.created',
  'session.usage.updated',
  'error',
};

/// Translates what OpenAI sends during one call. Emits [CallEnded] once, as the
/// last event.
final class ChatGptEvents {
  new({
    required this._emit,
    required this._onTextAccepted,
    required this._onTooManyTokens,
    required Timer Function(Duration, void Function()) startTimer,
    required this._log,
  }) : _user = _Speaker(
         onStarted: () => _emit(const UserStartedSpeaking()),
         onStopped: () => _emit(const UserStoppedSpeaking()),
         startTimer: startTimer,
       ),
       _voice = _Speaker(
         onStarted: () => _emit(const VoiceStartedSpeaking()),
         onStopped: () => _emit(const VoiceStoppedSpeaking()),
         startTimer: startTimer,
       );

  final void Function(VoiceEvent) _emit;
  final void Function() _onTextAccepted;
  final void Function() _onTooManyTokens;
  final AppLogger _log;
  final _Speaker _user;
  final _Speaker _voice;
  bool _isReady = false;
  bool _hasEnded = false;

  void receive(String message) {
    if (_hasEnded) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(message);
    } on FormatException {
      _warn('Skipped a message from OpenAI that is not JSON');
      return;
    }
    if (decoded case final Map<String, dynamic> fields) {
      _onMessage(fields);
      return;
    }
    _warn('Skipped a message from OpenAI that is not an object');
  }

  /// For an end that OpenAI didn't announce, such as a lost connection.
  void end(CallEnd reason) {
    if (_hasEnded) return;
    _hasEnded = true;
    _user.cancelTimer();
    _voice.cancelTimer();
    _emit(CallEnded(reason));
  }

  void _onMessage(Map<String, dynamic> message) {
    switch (message) {
      case {'type': 'session.started'}:
        _isReady = true;
        _emit(const CallReady());
      case {
        'type': 'input_transcript.added',
        'item': {'text': final String words},
      }:
        _user.speak(words);
      case {
        'type': 'output_transcript.added',
        'item': {'text': final String words},
      }:
        _voice.speak(words);
      case {
        'type': 'turn.created',
        'turn': {
          'id': final String id,
          'role': final String role,
          'transcript': final String transcript,
        },
      }:
        _onTurnStarted(role, id, transcript);
      case {
        'type': 'turn.delta',
        'turn_id': final String id,
        'delta': final String words,
      }:
        _onTurnContinued(id, words);
      case {
        'type': 'turn.done',
        'turn': {
          'id': final String id,
          'role': final String role,
          'transcript': final String transcript,
        },
      }:
        _onTurnDone(role, id, transcript);
      case {
        'type': 'delegation.created',
        'item': {
          'type': 'delegation',
          'target': 'client',
          'id': final String id,
          'content': final List<Object?> content,
        },
      }:
        _onHandedOver(id, content);
      case {
        'type': 'session.usage.updated',
        'usage': {'audio_duration_ms': final int milliseconds},
      }:
        _emit(AllowanceUsed(Duration(milliseconds: milliseconds)));
      case {'type': 'session.closed'}:
        _onClosed(message['reason']);
      case {
        'type': 'session.context.appended' || 'delegation.context.appended',
      }:
        _onTextAccepted();
      case {'type': 'error', 'error': final Map<String, dynamic> error}:
        _onError(error);
      case {'type': final String type} when _usedTypes.contains(type):
        _warn('Skipped an unreadable $type message from OpenAI');
      case {'type': String()}:
        break;
      case _:
        _warn('Skipped a message from OpenAI without a type');
    }
  }

  void _onTurnStarted(String role, String id, String transcript) {
    final speaker = _speakerWithRole(role);
    if (speaker == null) return;
    speaker.startTurn(id, transcript);
    _reportWords(speaker, id, speaker.text, VoiceTurn.ongoing);
  }

  void _onTurnContinued(String id, String words) {
    final speaker = [_user, _voice].where((it) => it.turnId == id).firstOrNull;
    if (speaker == null) return;
    speaker.text += words;
    _reportWords(speaker, id, speaker.text, VoiceTurn.ongoing);
  }

  void _onTurnDone(String role, String id, String transcript) {
    final speaker = _speakerWithRole(role);
    if (speaker == null) return;
    final text = speaker.finishTurn(id, transcript);
    _reportWords(speaker, id, text, _endOfTurn(text));
    speaker.stop();
  }

  _Speaker? _speakerWithRole(String role) => switch (role) {
    'user' => _user,
    'assistant' => _voice,
    _ => null,
  };

  /// OpenAI has no message for an interruption. It ends the voice's turn early,
  /// after the user's first words. A quick answer to a finished sentence looks
  /// the same, except for how the voice's text ends.
  VoiceTurn _endOfTurn(String text) =>
      _user.isSpeaking && !endsWithSentence(text)
      ? VoiceTurn.cutOff
      : VoiceTurn.finished;

  void _reportWords(_Speaker speaker, String id, String words, VoiceTurn turn) {
    final text = words.trim();
    if (text.isEmpty) return;
    _emit(
      speaker == _voice
          ? VoiceSaid(turnId: id, text: text, turn: turn)
          : UserSaid(
              turnId: id,
              text: text,
              isFinal: turn != VoiceTurn.ongoing,
            ),
    );
  }

  void _onHandedOver(String id, List<Object?> content) {
    final text = [
      for (final part in content)
        if (part case {'type': 'input_text', 'text': final String text}) text,
    ].join().trim();
    if (text.isEmpty) {
      _warn('Skipped an empty hand-off from OpenAI');
      return;
    }
    _emit(RequestHandedOver(id: id, text: text));
  }

  void _onClosed(Object? reason) {
    switch (reason) {
      case 'client_request' || 'close_requested':
        end(const HungUp());
      case 'expired':
        end(const TimeLimitReached());
      case 'content':
        end(const CallRefused());
      case 'connection_lost' || 'remote_hangup':
        end(const ConnectionLost());
      case _:
        _warn('OpenAI ended the call for an unknown reason: $reason');
        end(const ConnectionLost());
    }
  }

  void _onError(Map<String, dynamic> error) {
    final message = error['message'];
    if (message is String && _tooManyTokens.hasMatch(message)) {
      _warn('OpenAI dropped a text with too many tokens');
      _onTooManyTokens();
      return;
    }
    _warn('OpenAI reported an error: ${error['code']}');
    if (_isReady) return;
    end(CallRefused(providerMessage: message is String ? message : null));
  }

  void _warn(String message) => _log.warning(message, tag: liveLogTag);
}

final class _Speaker {
  new({
    required this._onStarted,
    required this._onStopped,
    required this._startTimer,
  });

  /// In real calls, the voice's turn was done about 2 seconds after its last
  /// word. The user's stayed open for 12 seconds when the voice didn't answer.
  static const _longestPause = Duration(seconds: 3);

  final void Function() _onStarted;
  final void Function() _onStopped;
  final Timer Function(Duration, void Function()) _startTimer;

  /// The open turn. Its first words arrive before it does.
  String? turnId;
  String text = '';
  Timer? _pause;

  bool get isSpeaking => _pause != null;

  void speak(String words) {
    if (turnId == null) text += words;
    final wasSpeaking = isSpeaking;
    _pause?.cancel();
    _pause = _startTimer(_longestPause, stop);
    if (!wasSpeaking) _onStarted();
  }

  void stop() {
    if (!isSpeaking) return;
    cancelTimer();
    _onStopped();
  }

  void cancelTimer() {
    _pause?.cancel();
    _pause = null;
  }

  void startTurn(String id, String transcript) {
    text = turnId == null ? _withLostWords(transcript) : transcript;
    turnId = id;
  }

  String finishTurn(String id, String transcript) {
    if (turnId != null && turnId != id) return transcript;
    final said = _withLostWords(transcript);
    turnId = null;
    text = '';
    return said;
  }

  /// When both talk at once, OpenAI can leave the first words out of the turn.
  String _withLostWords(String transcript) =>
      text.endsWith(transcript) ? text : transcript;
}
