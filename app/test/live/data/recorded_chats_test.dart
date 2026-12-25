import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:apollo/chat/domain/chat_service.dart';
import 'package:apollo/live/data/hermes_live_chat.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/quick_look.dart';
import 'package:apollo/live/domain/spoken_signal.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:json_rpc_2/json_rpc_2.dart' as json_rpc_2;

import '../../support/chat_fakes.dart';
import '../../support/noise_rpc_server.dart';
import '../domain/fake_timers.dart';
import 'live_chat_events.dart';

typedef _Json = Map<String, Object?>;
typedef _Entry = ({String method, _Json params});

const _recordings = 'test/live/data/recorded_chats';

List<_Entry> _entriesOf(String recording) => [
  for (final entry in (jsonDecode(
    File('$_recordings/$recording.json').readAsStringSync(),
  ) as List<Object?>).cast<_Json>())
    (method: entry['method']! as String, params: entry['params']! as _Json),
];

/// Plays what a real Hermes sent to the app's own chat, with what the user did
/// in between.
final class _Replay {
  new(this._entries);

  final List<_Entry> _entries;
  final _sent = <String, Completer<String>>{};
  final _pendingSends = <String, bool>{};
  final _stopAsked = Completer<void>();
  final _stopAnswer = Completer<bool>();
  final _recorded = <_Json>[];
  Completer<void>? _catchingUp;
  late json_rpc_2.Peer _hermes;
  late ChatService _service;
  late LiveChat _chat;

  Future<String> run() async {
    final connection = await connectChat(_serve);
    final stack = await TestChatStack.open(gateway: connection.client);
    _service = stack.service;
    await _service.connect(connection.target);
    final chat = _chat = await HermesLiveChat.open(
      service: _service,
      idGenerator: stack.idGenerator,
      conversationId: 'chat',
      startTimer: FakeTimers().start,
      describeStep: (step) => step.toolName ?? '',
    );
    final events = <String>[];
    chat.events.map(describe).listen(events.add);

    for (final entry in _entries) {
      await _doWhatCameBefore(entry);
      if (entry.method == 'reconnect') {
        await _arrived();
        _catchingUp = Completer();
        await connection.reconnect();
      } else if (entry.method == 'stop') {
        _stopAnswer.complete(entry.params['stopped']! as bool);
      } else if (entry.method != 'send' && entry.method != 'respond') {
        final params = await _withRealIds(entry.params);
        if (entry.method == 'message') _recorded.add(params);
        _hermes.sendNotification(entry.method, params);
        if (entry.method == 'step') await _answerHistory();
      }
    }
    await _arrived();
    await chat.close();
    await stack.dispose();
    var said = events.join('\n');
    for (final MapEntry(key: letter, value: sent) in _sent.entries) {
      said = said.replaceAll(await sent.future, letter);
    }
    return said;
  }

  void _serve(json_rpc_2.Peer peer) {
    _hermes = peer;
    peer
      ..registerMethod(
        'sync',
        (json_rpc_2.Parameters _) => {
          'conversations': <Object>[],
          'prompts': <Object>[],
          ...emptySyncMetadata,
          'inbox': <Object>[],
        },
      )
      ..registerMethod(
        'commands',
        (json_rpc_2.Parameters _) => {'commands': <Object>[]},
      )
      ..registerMethod('history', (json_rpc_2.Parameters params) async {
        await _catchingUp?.future;
        final afterId = params['after_id'].asInt;
        return {
          'conversation_id': 'chat',
          'has_more': false,
          'unchanged': false,
          'fingerprint': '',
          'messages': [
            for (final message in _recorded)
              if (message['message_id'] case final int id when id > afterId)
                {...message, 'steps': <Object>[]},
          ],
        };
      })
      ..registerMethod('send', (json_rpc_2.Parameters params) {
        final id = params['client_message_id'].asString;
        final letter = _sent.keys.firstWhere(
          (letter) => !_sent[letter]!.isCompleted,
        );
        _sent[letter]!.complete(id);
        return {
          'conversation_id': 'chat',
          'client_message_id': id,
          'deduplicated': false,
          'pending': _pendingSends[letter],
        };
      })
      ..registerMethod('stop', (json_rpc_2.Parameters _) async {
        _stopAsked.complete();
        return {'conversation_id': 'chat', 'stopped': await _stopAnswer.future};
      });
  }

  /// After a reconnect, Hermes first repeats what is going on.
  Future<void> _answerHistory() async {
    final catchingUp = _catchingUp;
    if (catchingUp == null || catchingUp.isCompleted) return;
    catchingUp.complete();
    await _arrived();
  }

  /// Hermes answers most calls only after it sent what they led to.
  Future<void> _doWhatCameBefore(_Entry entry) async {
    final mentioned = entry.params['client_message_id'];
    if (mentioned is String && !_sent.containsKey(mentioned)) {
      await _send(mentioned);
    }
    final isStop =
        entry.method == 'stop' ||
        entry.params['status'] == 'stopped' ||
        entry.params['removed'] == true;
    if (!isStop || _stopAsked.isCompleted) return;
    await _arrived();
    unawaited(
      _handOver(
        'stop',
        'Stop all of that',
        answer: SpokenSignal.stopHermes.phrase,
      ),
    );
    await _stopAsked.future;
  }

  Future<void> _send(String letter) async {
    await _arrived();
    final params = _entries
        .firstWhere(
          (entry) =>
              entry.method == 'send' &&
              entry.params['client_message_id'] == letter,
        )
        .params;
    final text = params['text']! as String;
    final sent = _sent[letter] = Completer<String>();
    _pendingSends[letter] = params['pending']! as bool;
    if (params['from_live']! as bool) {
      await _handOver(letter, text);
      await _handOver(letter, text);
    } else {
      await _service.enqueueMessage(conversationId: 'chat', rawText: text);
      unawaited(_service.flushOutbox());
    }
    await sent.future;
  }

  Future<void> _handOver(
    String requestId,
    String text, {
    String answer = 'On it.',
  }) {
    _chat.hear(
      UserSaid(turnId: 'user-$requestId', text: text, isFinal: true),
      isTellingNews: false,
      screen: null,
    );
    final handOver = _chat.handOver(
      requestId: requestId,
      text: text,
      canShowScreen: true,
      canControlPhone: true,
      lookFirst: (_, {required needsScreen}) async => const ForHermes(),
    );
    _chat.hear(
      VoiceSaid(
        turnId: 'voice-$requestId',
        text: answer,
        turn: VoiceTurn.finished,
      ),
      isTellingNews: false,
      screen: null,
    );
    return handOver;
  }

  Future<_Json> _withRealIds(_Json params) async => {
    ...params,
    if (params['client_message_id'] case final String letter)
      'client_message_id': await _sent[letter]!.future,
    if (params['merged_client_message_ids'] case final List<Object?> letters)
      'merged_client_message_ids': [
        for (final letter in letters) await _sent[letter]!.future,
      ],
  };

  /// Everything Hermes sent before its answer to this has arrived by then.
  Future<void> _arrived() async {
    await _service.fetchMessagesAfter('chat', 1 << 40);
    await pumpEventQueue();
  }
}

void main() {
  group('What Hermes really sent', () {
    const outcomes = {
      'two': '''
phone for C
result for "Also check the weather; And book a table for two"
→ Train at 9, sunny, table booked.
finished B
finished C
phone off limits
''',
      'late': '''
unrequested
→ The train leaves at nine in the morning.
phone for B
result for "Also check the weather"
→ Tomorrow is sunny.
finished B
phone off limits
''',
      'early': '''
phone for A
result for "Find me a train to Porto"
→ Reply one.
finished A
phone off limits
phone for B
result for "Also check the weather"
→ Fake LLM reply.
finished B
phone off limits
''',
      'split': '''
phone for B
phone for C
result for "Also check the weather; And book a table"
→ All three are done.
finished B
finished C
phone off limits
''',
      'order-file': '''
phone for A
result for "Find me a train to Porto"
→ Reply A.
finished A
phone off limits
phone for B
result for "Book ten tables from this list"
→ Reply C.
finished B
phone off limits
phone for C
result for "Make it two tables instead"
→ Fake LLM reply.
finished C
phone off limits
''',
      'order-then': '''
phone for A
result for "Find me a train to Porto"
→ Reply A.
finished A
phone off limits
phone for B
phone for C
result for "Book ten tables from this list; Make it two tables instead"
→ Reply B and C.
finished B
finished C
phone off limits
''',
      'subagent': '''
phone for B
result for "Also check the weather"
→ Trains and weather done.
finished B
phone off limits
unrequested
→ Fake LLM reply.
''',
      'odd-text': '''
phone for C
unrequested
→ 📖 Hermes Commands
phone for B
result for "/help; "Quote" [brackets] /slash — dash second line 日本語"
→ ok
finished C
finished B
phone off limits
''',
      'background': '''
phone for A
result for "Start the backup"
→ I started the backup.
finished A
phone off limits
unrequested
→ The backup has finished.
''',
      'background-mid': '''
phone for A
result for "Start the backup"
→ I started the backup.
finished A
phone off limits
phone for B
result for "Find a train"
→ Reply X.
finished B
phone off limits
unrequested
→ Reply Y.
''',
      'news-busy-live': '''
unrequested
→ I started the backup.
unrequested
→ The backup is finished and verified.
phone for B
result for "Check the weather"
→ Reply Z.
finished B
phone off limits
''',
      'failure': '''
phone for A
phone for B
failure for "Find me a train to Porto; Also check the weather"
→ custom rejected this request as malformed, so the model didn't answer.
finished A
finished B
phone off limits
''',
      'question': '''
question
→ Which station?
The choices are: Oriente; Santa Apolónia.
withdrawn clarify
unrequested
→ From Oriente at 9.
''',
      'steer-choice-question': '''
question
→ Which station?
The choices are: Oriente; Santa Apolónia.
withdrawn clarify
phone for B
result for "Oriente. Also check the weather"
→ From Oriente at 9, and it is sunny.
finished B
phone off limits
''',
      'approval': '''
approval
approval of "rm -rf /tmp/apollo-t7-folder"
withdrawn approval
approval gone
phone for B
result for "Yes; Also check the weather"
→ Fake LLM reply.
finished Y
finished B
phone off limits
''',
      'stop': '''
stop asked
note
→ Hermes no longer works on "Also check the weather".
finished B
note
→ Hermes has stopped.
finished stop
phone for C
result for "What is the weather tomorrow?"
→ Tomorrow is sunny.
finished C
phone off limits
''',
      'stop-now': '''
stop asked
note
→ Hermes has stopped.
finished stop
phone for C
result for "What is the weather tomorrow?"
→ Tomorrow is sunny.
finished C
phone off limits
''',
      'stop-prompt': '''
approval
approval of "rm -rf /tmp/apollo-t7-folder"
stop asked
withdrawn approval
approval gone
note
→ Hermes has stopped.
finished stop
''',
      'stop-queued': '''
phone for A
result for "Find me a train to Porto"
→ Reply A.
finished A
phone off limits
phone for B
stop asked
phone off limits
note
→ Hermes has stopped.
finished stop
note
→ Hermes no longer works on "Book ten tables".
finished B
phone for C
result for "What time is it?"
→ Reply C.
finished C
phone off limits
''',
      'stop-queued-file': '''
phone for A
result for "Find me a train to Porto"
→ Reply A.
finished A
phone off limits
phone for B
stop asked
phone off limits
note
→ Hermes has stopped.
finished stop
note
→ Hermes no longer works on "And a taxi".
finished D
note
→ Hermes no longer works on "Book ten tables from this list".
finished B
phone for C
result for "What time is it?"
→ Reply C.
finished C
phone off limits
''',
      'stop-news-waiting': '''
phone for A
result for "Start the backup"
→ I started the backup.
finished A
phone off limits
stop asked
note
→ Hermes no longer works on "Check the weather".
finished B
note
→ Hermes has stopped.
finished stop
''',
      'reconnect': '''
phone for A
phone for B
phone off limits
phone for B
phone for C
result for "Find me a train to Porto; Also check the weather; And book a table"
→ Train, weather and table.
finished A
finished B
finished C
phone off limits
''',
    };
    for (final MapEntry(key: recording, value: expected) in outcomes.entries) {
      test('should reach the voice right for $recording', () async {
        expect(await _Replay(_entriesOf(recording)).run(), expected.trim());
      });
    }
  });
}
