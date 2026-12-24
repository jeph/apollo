import 'dart:convert';
import 'dart:io';

import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/config/domain/log_level.dart';
import 'package:apollo/live/data/chat_gpt_commands.dart';
import 'package:apollo/live/data/chat_gpt_events.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/live_call.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:flutter_test/flutter_test.dart';

import '../domain/fake_timers.dart';
import '../domain/fake_voice_call.dart';

final class _FailingLogSink implements LogSink {
  @override
  void write(LogEntry entry) => fail('Real messages are readable: $entry');
}

typedef _Replay = ({
  List<VoiceEvent> conversation,
  List<LiveState> states,
  List<LiveState> statesWhenAudible,
});

const _recordings = '../dev/fake-voice/recordings';

List<Map<String, dynamic>> _entriesOf(String recording) => (jsonDecode(
  File('$_recordings/$recording.json').readAsStringSync(),
) as List<dynamic>).cast();

bool _isPartOfConversation(VoiceEvent event) => switch (event) {
  UserSaid(:final isFinal) => isFinal,
  VoiceSaid(:final turn) => turn != VoiceTurn.ongoing,
  RequestHandedOver() => true,
  _ => false,
};

/// `voice` entries are when the voice was heard to start and stop.
Future<_Replay> _replay(String recording) async {
  final voice = FakeVoiceCall();
  final timers = FakeTimers();
  final call = LiveCall(
    voice: voice,
    quietTime: null,
    startTimer: timers.start,
  );
  final states = call.states.toList();
  final events = call.events.toList();
  final chatGpt = ChatGptEvents(
    emit: voice.emit,
    startTimer: timers.start,
    log: FilteringAppLogger(
      minimumLevel: LogLevel.debug,
      sink: _FailingLogSink(),
    ),
  );
  final statesWhenAudible = <LiveState>[];
  var now = Duration.zero;
  call.start();
  for (final entry in _entriesOf(recording)) {
    final at = Duration(milliseconds: ((entry['at'] as num) * 1000).round());
    timers.elapse(at - now);
    now = at;
    if (entry['kind'] == 'event') chatGpt.receive(jsonEncode(entry['data']));
    if (entry['kind'] == 'voice') statesWhenAudible.add(call.state);
  }
  return (
    conversation: (await events).where(_isPartOfConversation).toList(),
    states: await states,
    statesWhenAudible: statesWhenAudible,
  );
}

const _listening = LiveOngoing(phase: LivePhase.listening);
const _userSpeaking = LiveOngoing(
  phase: LivePhase.listening,
  isUserSpeaking: true,
);
const _handedOver = LiveOngoing(
  phase: LivePhase.listening,
  isUserSpeaking: true,
  openRequests: 1,
);
const _bothSpeaking = LiveOngoing(
  phase: LivePhase.talking,
  isUserSpeaking: true,
  openRequests: 1,
);
const _talking = LiveOngoing(phase: LivePhase.talking, openRequests: 1);
const _waiting = LiveOngoing(phase: LivePhase.listening, openRequests: 1);

void main() {
  group('Recorded calls', () {
    test('should tell a result in the turn that answers small talk', () async {
      final replay = await _replay('result-during-small-talk');

      expect(replay.conversation, const [
        RequestHandedOver(
          id: 'item_17',
          text:
              'Hi—please find me a table for two near Porte d’Auteuil '
              'tonight, around eight.',
        ),
        UserSaid(
          turnId: 'turn_1',
          text:
              'Hi—please find me a table for two near Porte d’Auteuil '
              'tonight, around eight.',
          isFinal: true,
        ),
        VoiceSaid(
          turnId: 'turn_2',
          text: 'I’ll look for a table for two nearby, around eight.',
          turn: VoiceTurn.finished,
        ),
        UserSaid(
          turnId: 'turn_3',
          text: 'By the way, how do I say thank you in Portuguese?',
          isFinal: true,
        ),
        VoiceSaid(
          turnId: 'turn_4',
          text:
              'Say “obrigado” if you’re male, or “obrigada” if you’re female. '
              'I also found Canto da Vila, with a table for two at eight '
              'fifteen, about a six-minute walk away. Want me to book it?',
          turn: VoiceTurn.finished,
        ),
      ]);
      expect(replay.states, const [
        LiveOngoing(),
        _listening,
        _userSpeaking,
        _handedOver,
        _bothSpeaking,
        _talking,
        _waiting,
        _handedOver,
        _bothSpeaking,
        _talking,
        _waiting,
        LiveEnded(HungUp()),
      ]);
    });

    test('should show that one of three results was never told', () async {
      final replay = await _replay('three-results-one-lost');

      expect(replay.conversation, const [
        RequestHandedOver(
          id: 'item_16',
          text:
              'Hi—please find me a table for two near Porte d’Auteuil '
              'tonight, around eight.',
        ),
        UserSaid(
          turnId: 'turn_1',
          text:
              'Hi—please find me a table for two near Porte d’Auteuil '
              'tonight, around eight.',
          isFinal: true,
        ),
        VoiceSaid(
          turnId: 'turn_2',
          text: 'I’ll look for a table near Porte d’Auteuil around eight.',
          turn: VoiceTurn.finished,
        ),
        VoiceSaid(
          turnId: 'turn_3',
          text:
              'Canto da Vila has a table for two at 8:15. Rain is expected '
              'after nine, so bring an umbrella in case you head out later.',
          turn: VoiceTurn.finished,
        ),
      ]);
      expect(replay.states, const [
        LiveOngoing(),
        _listening,
        _userSpeaking,
        _handedOver,
        _bothSpeaking,
        _talking,
        _waiting,
        _talking,
        _waiting,
        LiveEnded(HungUp()),
      ]);
    });

    test('should show that later results were never told', () async {
      final replay = await _replay('later-results-never-spoken');

      expect(replay.conversation, const [
        RequestHandedOver(
          id: 'item_18',
          text:
              'Hi — please find me a table for two near Portas do Sol '
              'tonight, around eight.',
        ),
        UserSaid(
          turnId: 'turn_1',
          text:
              'Hi — please find me a table for two near Portas do Sol '
              'tonight, around eight.',
          isFinal: true,
        ),
        VoiceSaid(
          turnId: 'turn_2',
          text: 'I’m on it.',
          turn: VoiceTurn.finished,
        ),
        VoiceSaid(
          turnId: 'turn_3',
          text: 'Canto da Vila has a table for two at 8:15.',
          turn: VoiceTurn.finished,
        ),
      ]);
      expect(replay.states, const [
        LiveOngoing(),
        _listening,
        _userSpeaking,
        _handedOver,
        _bothSpeaking,
        _talking,
        _waiting,
        _talking,
        _waiting,
        LiveEnded(HungUp()),
      ]);
    });

    test('should hand over a question about the screen', () async {
      final replay = await _replay('shared-screen');

      expect(replay.conversation, const [
        RequestHandedOver(
          id: 'item_18',
          text:
              'Look at the screen I am sharing. What is the big word on it? '
              'Just say the word.',
        ),
        UserSaid(
          turnId: 'turn_1',
          text:
              'Look at the screen I am sharing. What is the big word on it? '
              'Just say the word.',
          isFinal: true,
        ),
        VoiceSaid(
          turnId: 'turn_2',
          text: 'Let me check the shared screen.',
          turn: VoiceTurn.finished,
        ),
      ]);
      expect(replay.states, const [
        LiveOngoing(),
        _listening,
        _userSpeaking,
        _handedOver,
        _bothSpeaking,
        _talking,
        _waiting,
        LiveEnded(HungUp()),
      ]);
    });

    test('should tell that the voice cannot see the screen', () async {
      final replay = await _replay('cannot-see-screen');

      expect(replay.conversation, const [
        RequestHandedOver(
          id: 'item_18',
          text:
              'Look at the screen I am sharing. What is the big word on it? '
              'Just say the word.',
        ),
        UserSaid(
          turnId: 'turn_1',
          text:
              'Look at the screen I am sharing. What is the big word on it? '
              'Just say the word.',
          isFinal: true,
        ),
        VoiceSaid(
          turnId: 'turn_2',
          text: 'I’ll check.',
          turn: VoiceTurn.finished,
        ),
        VoiceSaid(
          turnId: 'turn_3',
          text: 'I can’t see it.',
          turn: VoiceTurn.finished,
        ),
      ]);
      expect(replay.states, const [
        LiveOngoing(),
        _listening,
        _userSpeaking,
        _handedOver,
        _bothSpeaking,
        _talking,
        _waiting,
        _talking,
        _waiting,
        LiveEnded(HungUp()),
      ]);
    });

    for (final recording in const [
      'result-during-small-talk',
      'three-results-one-lost',
      'later-results-never-spoken',
      'shared-screen',
      'cannot-see-screen',
    ]) {
      test('should talk whenever the voice is heard in $recording', () async {
        final replay = await _replay(recording);

        expect(replay.statesWhenAudible, isNotEmpty);
        expect(
          replay.statesWhenAudible,
          everyElement(anyOf(_talking, _bothSpeaking)),
        );
      });
    }

    test('should send what OpenAI accepted in a real call', () {
      final sent = [
        for (final entry in _entriesOf('result-during-small-talk'))
          if (entry['kind'] == 'sent') entry['data'],
      ];

      final messages = [
        ...noteMessages(
          'Checking restaurants near Portas do Sol.',
          requestId: 'item_17',
        ),
        ...sayMessages(
          'Found one: Canto da Vila has a table for two at 8:15, a six minute '
          'walk away. Ask whether to book it.',
          requestId: 'item_17',
        ),
        closeMessage,
      ];

      expect(messages.map(jsonDecode), sent);
    });
  });
}
