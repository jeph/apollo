import 'dart:convert';

import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/config/domain/log_level.dart';
import 'package:apollo/live/data/chat_gpt_events.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:flutter_test/flutter_test.dart';

import '../domain/fake_timers.dart';

final class _RecordingLogSink implements LogSink {
  final entries = <LogEntry>[];

  @override
  void write(LogEntry entry) => entries.add(entry);
}

const Map<String, Object?> _started = {
  'type': 'session.started',
  'session': {'id': 'call', 'status': 'active', 'expires_at': 1800000000},
};

Map<String, Object?> _userWords(String text) => {
  'type': 'input_transcript.added',
  'item': {'id': 'words', 'type': 'input_transcript', 'text': text},
};

Map<String, Object?> _voiceWords(String text) => {
  'type': 'output_transcript.added',
  'item': {'id': 'words', 'type': 'output_transcript', 'text': text},
};

Map<String, Object?> _turnCreated(String id, String role, String transcript) =>
    {
      'type': 'turn.created',
      'turn': {'id': id, 'role': role, 'transcript': transcript},
    };

Map<String, Object?> _turnDelta(String id, String delta) => {
  'type': 'turn.delta',
  'turn_id': id,
  'delta': delta,
};

Map<String, Object?> _turnDone(String id, String role, String transcript) => {
  'type': 'turn.done',
  'turn': {'id': id, 'role': role, 'transcript': transcript},
};

Map<String, Object?> _handOff(String id, List<String> texts) => {
  'type': 'delegation.created',
  'item': {
    'id': id,
    'type': 'delegation',
    'target': 'client',
    'content': [
      for (final text in texts) {'type': 'input_text', 'text': text},
    ],
  },
};

Map<String, Object?> _error(String code, String message) => {
  'type': 'error',
  'error': {'code': code, 'message': message},
};

void main() {
  late List<VoiceEvent> events;
  late int accepted;
  late int dropped;
  late FakeTimers timers;
  late _RecordingLogSink log;
  late ChatGptEvents chatGpt;

  setUp(() {
    events = [];
    accepted = 0;
    dropped = 0;
    timers = FakeTimers();
    log = _RecordingLogSink();
    chatGpt = ChatGptEvents(
      emit: events.add,
      onTextAccepted: () => accepted++,
      onTooManyTokens: () => dropped++,
      startTimer: timers.start,
      log: FilteringAppLogger(minimumLevel: LogLevel.debug, sink: log),
    );
  });

  void receive(List<Map<String, Object?>> messages) =>
      messages.map(jsonEncode).forEach(chatGpt.receive);

  group('Starting', () {
    test('should be ready once the session has started', () {
      receive([_started]);

      expect(events, const [CallReady()]);
    });

    test('should be refused with the reason when OpenAI never starts', () {
      receive([_error('invalid_model', 'This model does not exist.')]);

      expect(events, const [
        CallEnded(CallRefused(providerMessage: 'This model does not exist.')),
      ]);
    });
  });

  group('Speaking', () {
    test('should start with the first words, before the turn does', () {
      receive([_voiceWords(' Canto')]);

      expect(events, const [VoiceStartedSpeaking()]);
    });

    test('should stop after the last words of the turn', () {
      receive([
        _voiceWords(' Hello.'),
        _turnCreated('greeting', 'assistant', ' Hello.'),
        _turnDone('greeting', 'assistant', ' Hello.'),
      ]);

      expect(events, const [
        VoiceStartedSpeaking(),
        VoiceSaid(turnId: 'greeting', text: 'Hello.', turn: VoiceTurn.ongoing),
        VoiceSaid(turnId: 'greeting', text: 'Hello.', turn: VoiceTurn.finished),
        VoiceStoppedSpeaking(),
      ]);
    });

    test('should stop by itself when no turn ever ends', () {
      receive([_userWords(' Hm'), _voiceWords(' Canto')]);

      timers.elapse(const Duration(seconds: 3));

      expect(events, const [
        UserStartedSpeaking(),
        VoiceStartedSpeaking(),
        UserStoppedSpeaking(),
        VoiceStoppedSpeaking(),
      ]);
    });

    test('should go on through the pauses between words', () {
      receive([_voiceWords(' Canto')]);
      timers.elapse(const Duration(milliseconds: 2900));
      receive([_voiceWords(' da Vila')]);

      timers.elapse(const Duration(milliseconds: 2900));

      expect(events, const [VoiceStartedSpeaking()]);
    });

    test('should start again when words follow a long pause', () {
      receive([
        _userWords(' Find a'),
        _turnCreated('request', 'user', ' Find a'),
      ]);
      timers.elapse(const Duration(seconds: 3));

      receive([_userWords(' table'), _turnDelta('request', ' table')]);

      expect(events, const [
        UserStartedSpeaking(),
        UserSaid(turnId: 'request', text: 'Find a', isFinal: false),
        UserStoppedSpeaking(),
        UserStartedSpeaking(),
        UserSaid(turnId: 'request', text: 'Find a table', isFinal: false),
      ]);
    });

    test('should stop once when the turn ends after a long pause', () {
      receive([
        _voiceWords(' Hello.'),
        _turnCreated('greeting', 'assistant', ' Hello.'),
      ]);
      timers.elapse(const Duration(seconds: 3));

      receive([_turnDone('greeting', 'assistant', ' Hello.')]);

      expect(events, const [
        VoiceStartedSpeaking(),
        VoiceSaid(turnId: 'greeting', text: 'Hello.', turn: VoiceTurn.ongoing),
        VoiceStoppedSpeaking(),
        VoiceSaid(turnId: 'greeting', text: 'Hello.', turn: VoiceTurn.finished),
      ]);
    });

    test('should keep the user and the voice apart when both talk', () {
      receive([
        _userWords(' Thank'),
        _turnCreated('thanks', 'user', ' Thank'),
        _voiceWords(' You’re'),
        _userWords(' you.'),
        _turnDelta('thanks', ' you.'),
        _voiceWords(' welcome.'),
        _turnDone('thanks', 'user', ' Thank you.'),
        _turnCreated('welcome', 'assistant', ' You’re welcome.'),
        _turnDone('welcome', 'assistant', ' You’re welcome.'),
      ]);

      expect(events, const [
        UserStartedSpeaking(),
        UserSaid(turnId: 'thanks', text: 'Thank', isFinal: false),
        VoiceStartedSpeaking(),
        UserSaid(turnId: 'thanks', text: 'Thank you.', isFinal: false),
        UserSaid(turnId: 'thanks', text: 'Thank you.', isFinal: true),
        UserStoppedSpeaking(),
        VoiceSaid(
          turnId: 'welcome',
          text: 'You’re welcome.',
          turn: VoiceTurn.ongoing,
        ),
        VoiceSaid(
          turnId: 'welcome',
          text: 'You’re welcome.',
          turn: VoiceTurn.finished,
        ),
        VoiceStoppedSpeaking(),
      ]);
    });
  });

  group('What was said', () {
    test('should keep the first words that OpenAI leaves out of the turn', () {
      receive([
        _voiceWords(' Sure'),
        _voiceWords('.'),
        _turnCreated('answer', 'assistant', '.'),
        _turnDone('answer', 'assistant', '.'),
      ]);

      expect(events, const [
        VoiceStartedSpeaking(),
        VoiceSaid(turnId: 'answer', text: 'Sure.', turn: VoiceTurn.ongoing),
        VoiceSaid(turnId: 'answer', text: 'Sure.', turn: VoiceTurn.finished),
        VoiceStoppedSpeaking(),
      ]);
    });

    test('should not mix a turn with one that was never done', () {
      receive([
        _voiceWords(' One.'),
        _turnCreated('first', 'assistant', ' One.'),
        _voiceWords(' Two.'),
        _turnCreated('second', 'assistant', ' Two.'),
        _turnDone('second', 'assistant', ' Two.'),
      ]);

      expect(events, const [
        VoiceStartedSpeaking(),
        VoiceSaid(turnId: 'first', text: 'One.', turn: VoiceTurn.ongoing),
        VoiceSaid(turnId: 'second', text: 'Two.', turn: VoiceTurn.ongoing),
        VoiceSaid(turnId: 'second', text: 'Two.', turn: VoiceTurn.finished),
        VoiceStoppedSpeaking(),
      ]);
    });

    test('should report no words until there are some', () {
      receive([
        _userWords(' '),
        _turnCreated('request', 'user', ' '),
        _userWords(' Hi'),
        _turnDelta('request', ' Hi'),
      ]);

      expect(events, const [
        UserStartedSpeaking(),
        UserSaid(turnId: 'request', text: 'Hi', isFinal: false),
      ]);
    });
  });

  group('Interruptions', () {
    test('should be cut off when the user speaks over a sentence', () {
      receive([
        _voiceWords(' A table at eight,'),
        _turnCreated('result', 'assistant', ' A table at eight,'),
        _userWords(' Wait'),
        _turnDone('result', 'assistant', ' A table at eight,'),
      ]);

      expect(
        events,
        contains(
          const VoiceSaid(
            turnId: 'result',
            text: 'A table at eight,',
            turn: VoiceTurn.cutOff,
          ),
        ),
      );
    });

    test('should be cut off when the voice trails off', () {
      receive([
        _voiceWords(' Canto da Vila...'),
        _turnCreated('result', 'assistant', ' Canto da Vila...'),
        _userWords(' So'),
        _turnDone('result', 'assistant', ' Canto da Vila...'),
      ]);

      expect(
        events,
        contains(
          const VoiceSaid(
            turnId: 'result',
            text: 'Canto da Vila...',
            turn: VoiceTurn.cutOff,
          ),
        ),
      );
    });

    test('should be finished when the user answers a whole sentence', () {
      receive([
        _voiceWords(' “Book it?”'),
        _turnCreated('question', 'assistant', ' “Book it?”'),
        _userWords(' Yes'),
        _turnDone('question', 'assistant', ' “Book it?”'),
      ]);

      expect(
        events,
        contains(
          const VoiceSaid(
            turnId: 'question',
            text: '“Book it?”',
            turn: VoiceTurn.finished,
          ),
        ),
      );
    });

    test('should be finished without a full stop when nobody interrupts', () {
      receive([
        _voiceWords(' All done'),
        _turnCreated('result', 'assistant', ' All done'),
        _turnDone('result', 'assistant', ' All done'),
      ]);

      expect(
        events,
        contains(
          const VoiceSaid(
            turnId: 'result',
            text: 'All done',
            turn: VoiceTurn.finished,
          ),
        ),
      );
    });
  });

  group('Hand-offs', () {
    test('should hand over two requests from one turn', () {
      receive([
        _userWords(' Both, please.'),
        _turnCreated('request', 'user', ' Both, please.'),
        _handOff('table', ['Find a table for two.']),
        _handOff('tram', ['When is ', 'the last tram?']),
      ]);

      expect(events, const [
        UserStartedSpeaking(),
        UserSaid(turnId: 'request', text: 'Both, please.', isFinal: false),
        RequestHandedOver(id: 'table', text: 'Find a table for two.'),
        RequestHandedOver(id: 'tram', text: 'When is the last tram?'),
      ]);
    });

    test('should skip a hand-off without a request and report it', () {
      receive([
        _handOff('blank', [' ']),
        _handOff('table', ['Find a table for two.']),
      ]);

      expect(events, const [
        RequestHandedOver(id: 'table', text: 'Find a table for two.'),
      ]);
      expect(log.entries, const [
        LogEntry(
          level: LogLevel.warning,
          message: 'Skipped an empty hand-off from OpenAI',
          tag: 'live',
        ),
      ]);
    });
  });

  group('Allowance', () {
    test('should report the voice time used so far', () {
      receive([
        {
          'type': 'session.usage.updated',
          'usage': {'audio_duration_ms': 11600, 'backend_model_usage': <int>[]},
          'usage_limit': {'status': null, 'reset_seconds': null},
        },
      ]);

      expect(events, const [AllowanceUsed(Duration(milliseconds: 11600))]);
    });
  });

  group('Ending', () {
    for (final (reason, end) in const [
      ('client_request', HungUp()),
      ('close_requested', HungUp()),
      ('expired', TimeLimitReached()),
      ('content', CallRefused()),
      ('connection_lost', ConnectionLost()),
      ('remote_hangup', ConnectionLost()),
      ('something_new', ConnectionLost()),
      (null, ConnectionLost()),
    ]) {
      test('should end as ${end.runtimeType} when OpenAI says $reason', () {
        receive([
          {'type': 'session.closed', 'reason': reason},
        ]);

        expect(events, [CallEnded(end)]);
      });
    }

    test('should report nothing after the end', () {
      receive([
        _voiceWords(' Canto'),
        {'type': 'session.closed', 'reason': 'expired'},
        _voiceWords(' da Vila'),
        _handOff('table', ['Find a table for two.']),
        {'type': 'session.closed', 'reason': 'client_request'},
      ]);
      chatGpt.end(const ConnectionLost());
      timers.elapse(const Duration(seconds: 3));

      expect(events, const [
        VoiceStartedSpeaking(),
        CallEnded(TimeLimitReached()),
      ]);
    });

    test('should end when the connection is lost without a message', () {
      receive([_started]);

      chatGpt.end(const ConnectionLost());

      expect(events, const [CallReady(), CallEnded(ConnectionLost())]);
    });
  });

  group('Texts given to the voice', () {
    test('should notice which ones OpenAI took', () {
      receive([
        _started,
        {'type': 'session.context.appended', 'start_ms': 200, 'end_ms': 400},
      ]);

      expect((accepted, dropped), (1, 0));
      expect(events, const [CallReady()]);
    });

    test('should notice and log one with too many tokens', () {
      receive([
        _started,
        _error(
          'invalid_value',
          'Context append text must not exceed 500 tokens.',
        ),
      ]);

      expect((accepted, dropped), (0, 1));
      expect(events, const [CallReady()]);
      expect(log.entries, const [
        LogEntry(
          level: LogLevel.warning,
          message: 'OpenAI dropped a text with too many tokens',
          tag: 'live',
        ),
      ]);
    });
  });

  group('Messages it cannot use', () {
    test('should go on after an error during the call', () {
      receive([
        _started,
        _error('invalid_value', 'Invalid value: secret words'),
        _voiceWords(' Hello.'),
      ]);

      expect(events, const [CallReady(), VoiceStartedSpeaking()]);
      expect(log.entries, const [
        LogEntry(
          level: LogLevel.warning,
          message: 'OpenAI reported an error: invalid_value',
          tag: 'live',
        ),
      ]);
    });

    test('should quietly ignore types it does not use', () {
      receive([
        {'type': 'session.updated', 'session': <String, Object?>{}},
        {'type': 'something.new'},
      ]);

      expect(events, isEmpty);
      expect(log.entries, isEmpty);
    });

    test('should ignore turns it cannot place', () {
      receive([
        _turnCreated('system', 'system', ' Hello'),
        _turnDelta('unknown', ' there'),
        _turnDone('system', 'system', ' Hello there'),
      ]);

      expect(events, isEmpty);
    });

    for (final (message, warning) in const [
      ('secret words', 'Skipped a message from OpenAI that is not JSON'),
      (
        '["secret words"]',
        'Skipped a message from OpenAI that is not an object',
      ),
      (
        '{"text":"secret words"}',
        'Skipped a message from OpenAI without a type',
      ),
      (
        '{"type":"turn.delta","delta":"secret words"}',
        'Skipped an unreadable turn.delta message from OpenAI',
      ),
      (
        '{"type":"input_transcript.added","item":"secret words"}',
        'Skipped an unreadable input_transcript.added message from OpenAI',
      ),
      (
        '{"type":"error","error":"secret words"}',
        'Skipped an unreadable error message from OpenAI',
      ),
    ]) {
      test('should go on and only report: $warning', () {
        chatGpt.receive(message);
        receive([_started]);

        expect(events, const [CallReady()]);
        expect(log.entries, [
          LogEntry(level: LogLevel.warning, message: warning, tag: 'live'),
        ]);
      });
    }
  });
}
