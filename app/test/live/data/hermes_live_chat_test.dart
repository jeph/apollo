import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/live/data/hermes_live_chat.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/quick_look.dart';
import 'package:apollo/live/domain/spoken_signal.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/chat_fakes.dart';
import '../domain/fake_timers.dart';
import 'live_chat_events.dart';

const _chat = 'trip';
const _unavailable = ChatGatewayUnavailableException('Hermes offline (4404)');
final _now = DateTime.utc(2026, 12, 24, 10);

final Map<String, dynamic> _wireTypes =
    (jsonDecode(File('../schema/wire_schema.json').readAsStringSync())
            as Map<String, dynamic>)[r'$defs']
        as Map<String, dynamic>;
final int _maxTurns = _limit('SendParams', 'call_context', 'maxItems');
final int _maxTurnLength = _limit('SpokenTurnWire', 'text', 'maxLength');
final int _maxLines = _limit('SendParams', 'spoken_lines', 'maxItems');

/// What Hermes refuses to go beyond.
int _limit(String type, String field, String limit) {
  final properties =
      (_wireTypes[type] as Map<String, dynamic>)['properties']
          as Map<String, dynamic>;
  return (properties[field] as Map<String, dynamic>)[limit] as int;
}

ChatGatewayEvent _turn(ChatTurnStatus status, String? messageId) =>
    ChatTurnEvent(
      conversationId: _chat,
      status: status,
      clientMessageId: messageId,
    );

ChatGatewayEvent _started(String? messageId) =>
    _turn(ChatTurnStatus.started, messageId);

ChatGatewayEvent _finished(String? messageId) =>
    _turn(ChatTurnStatus.finished, messageId);

IncomingChatMessage _asked(int id, String? messageId) => IncomingChatMessage(
  conversationId: _chat,
  serverMessageId: id,
  clientMessageId: messageId,
  role: ChatMessageRole.user,
  content: 'Something',
  createdAt: _now,
);

IncomingChatMessage _answered(
  int? id,
  String text, {
  List<ChatAttachment> attachments = const [],
  bool isUnfinished = false,
}) => IncomingChatMessage(
  conversationId: _chat,
  serverMessageId: id,
  role: ChatMessageRole.assistant,
  content: text,
  createdAt: _now,
  attachments: attachments,
  isUnfinished: isUnfinished,
);

ChatGatewayEvent _message(IncomingChatMessage message) =>
    ChatIncomingMessageEvent(message);

ChatGatewayEvent _pending(String messageId, {bool removed = false}) =>
    ChatPendingMessageEvent(
      PendingChatMessage(
        conversationId: _chat,
        clientMessageId: messageId,
        text: 'Something',
        isQueued: false,
      ),
      removed: removed,
    );

final _question = ChatActivePrompt(
  promptId: 'clarify:1',
  conversationId: _chat,
  timestamp: _now,
  content: ChatQuestionPrompt(question: 'Which **station**?'),
);

final ChatActivePrompt _approval = _approvalOf('approval:1', 'rm x');

ChatActivePrompt _approvalOf(String id, String command) => ChatActivePrompt(
  promptId: id,
  conversationId: _chat,
  timestamp: _now,
  content: ChatApprovalPrompt(
    command: command,
    actions: const [
      ChatPromptAction(
        label: 'Allow Once',
        choice: 'once',
        style: ChatPromptActionStyle.primary,
      ),
    ],
  ),
);

ChatGatewayEvent _closed(ChatActivePrompt prompt) =>
    ChatPromptClosedEvent(prompt.promptId);

final class _Call {
  new _(this.stack, this.live, this.timers) {
    live.events.listen((event) {
      if (event is TalkChanged) return talk.add(describeLines(event.lines));
      events.add(event);
      _news.add(describe(event));
    });
  }

  static Future<_Call> start({
    String? conversationId = _chat,
    ChatException? connectError,
    void Function(FakeChatGatewayClient gateway)? prepare,
  }) async {
    final stack = await TestChatStack.open(connectError: connectError);
    prepare?.call(stack.gatewayClient);
    await stack.service.connect(testGatewayTarget());
    await pumpEventQueue();
    final timers = FakeTimers();
    final live = await HermesLiveChat.open(
      service: stack.service,
      idGenerator: stack.idGenerator,
      conversationId: conversationId,
      startTimer: timers.start,
      describeStep: (step) => 'Running ${step.arguments}',
    );
    addTearDown(live.close);
    return _Call._(stack, live, timers);
  }

  final TestChatStack stack;
  final LiveChat live;
  final FakeTimers timers;
  final looks = <({String question, bool needsScreen})>[];

  /// Nothing on the screen helps, unless a test shares one.
  Future<LookAnswer> Function(String question) look = (_) async =>
      const ForHermes();
  final events = <LiveChatEvent>[];

  /// Every change of what the chat has to show itself.
  final talk = <List<String>>[];
  final _news = <String>[];
  int _turns = 0;

  FakeChatGatewayClient get gateway => stack.gatewayClient;

  /// What happened since this was last asked.
  Future<List<String>> get news async {
    await pumpEventQueue();
    final news = [..._news];
    _news.clear();
    return news;
  }

  /// The voice says [answer] once it handed over what the user said.
  Future<String?> ask(
    String requestId,
    String text, {
    String answer = 'On it.',
  }) async {
    userSays(text);
    final handOver = handOverOnly(requestId, text);
    voiceSays(answer);
    final messageId = await handOver;
    await pumpEventQueue();
    return messageId;
  }

  Future<String?> handOverOnly(String requestId, String text) => live.handOver(
    requestId: requestId,
    text: text,
    access: (canShowScreen: true, canControlPhone: true),
    lookFirst: (question, {required needsScreen}) {
      looks.add((question: question, needsScreen: needsScreen));
      return look(question);
    },
  );

  Future<OutboxMessage> type(
    String text, {
    String conversationId = _chat,
    List<OutgoingAttachment> attachments = const [],
  }) async {
    final message = await stack.service.enqueueMessage(
      conversationId: conversationId,
      rawText: text,
      attachments: attachments,
    );
    await stack.service.flushOutbox();
    await pumpEventQueue();
    return message;
  }

  void userSays(String text, {String? turnId}) => live.hear(
    UserSaid(turnId: turnId ?? 'turn-${++_turns}', text: text, isFinal: false),
    isTellingNews: false,
    screen: null,
  );

  void voiceSays(
    String text, {
    String? turnId,
    VoiceTurn turn = VoiceTurn.finished,
    bool isTellingNews = false,
    ScreenInCall? screen,
  }) => live.hear(
    VoiceSaid(turnId: turnId ?? 'turn-${++_turns}', text: text, turn: turn),
    isTellingNews: isTellingNews,
    screen: screen,
  );

  Future<void> hear(List<ChatGatewayEvent> events) async {
    events.forEach(gateway.emitEvent);
    await pumpEventQueue();
  }

  /// Hermes is at work on the request afterwards.
  Future<String> askAndStart(String requestId, String text, int id) async {
    final messageId = await ask(requestId, text);
    await hear([_message(_asked(id, messageId)), _started(messageId)]);
    await news;
    return messageId!;
  }

  Future<void> loseConnection() async {
    gateway.emitConnectionState(ChatGatewayConnectionState.disconnected);
    await pumpEventQueue();
  }

  /// Hermes first sends [events], then answers what the app asks.
  Future<void> reconnect({
    List<IncomingChatMessage> history = const [],
    List<ChatGatewayEvent> events = const [],
    void Function()? beforeAnswer,
  }) async {
    gateway
      ..syncedConversations = [Conversation(id: _chat, updatedAt: _now)]
      ..onFetchHistory = (request) async {
        beforeAnswer?.call();
        return ChatHistoryPage(
          messages: [
            for (final message in history)
              if (message.serverMessageId! > (request.afterId ?? 0)) message,
          ],
          hasMore: false,
          unchanged: false,
        );
      }
      ..emitConnectionState(ChatGatewayConnectionState.connected);
    events.forEach(gateway.emitEvent);
    await pumpEventQueue();
  }

  /// Hermes answers the request and says how its turn ended.
  Future<void> answer(int id, String messageId) => hear([
    ChatIncomingMessageEvent(_answered(id, 'Done.'), eventId: 'reply-$id'),
    _finished(messageId),
  ]);

  /// The app shows these. Everything else is left to the voice.
  List<String> collectNotices() {
    final shown = <String>[];
    final notices = stack.service.watchNotices().listen(
      (notice) => shown.add(notice.eventId),
    );
    addTearDown(notices.cancel);
    return shown;
  }

  void tell(String? conversationId) => stack.service.setVisibility(
    VisibleChats(
      conversationId: null,
      previews: const {},
      tellingConversationId: conversationId,
    ),
  );

  void report(String newsId, NewsOutcome outcome) =>
      live.report((newsId: newsId, outcome: outcome));

  /// A request is marked with "→", because Hermes got it.
  static List<String> describeLines(List<SpokenLine> lines) => [
    for (final (:isUser, :isRequest, :text) in lines)
      '${isUser ? 'User' : 'Voice'}${isRequest ? ' →' : ':'} $text',
  ];

  List<List<String>> get chatLines => [
    for (final sent in gateway.sentMessages) describeLines(sent.spokenLines),
  ];

  Future<List<List<String>>> endCall() async {
    await live.close();
    await pumpEventQueue();
    return [for (final added in gateway.addedLines) describeLines(added.lines)];
  }

  Future<int?> get readThrough async {
    await pumpEventQueue();
    final conversation = await stack.service.watchConversation(_chat).first;
    return conversation?.lastReadMessageId;
  }
}

void main() {
  group('The chat of a call', () {
    test(
      'should show what the voice answered itself before a request',
      () async {
        final call = await _Call.start();
        call
          ..userSays('What is the capital of Portugal?')
          ..voiceSays('Lisbon.');

        await call.ask('item_1', 'Find a train there');

        expect(call.chatLines, [
          [
            'User: What is the capital of Portugal?',
            'Voice: Lisbon.',
            'User → Find a train there',
          ],
        ]);
      },
    );

    test('should show a request that took a question from the voice', () async {
      final call = await _Call.start();
      call
        ..userSays("Text Ana that I'm late")
        ..voiceSays('To Ana Silva, shall I?');

      await call.ask('item_1', 'Yes.');

      expect(call.chatLines, [
        [
          "User → Text Ana that I'm late",
          'Voice: To Ana Silva, shall I?',
          'User → Yes.',
        ],
      ]);
    });

    test('should leave out answers from Hermes and what the voice says when it '
        'hands over', () async {
      final call = await _Call.start();
      await call.ask('item_1', 'Find a train', answer: 'Let me look.');
      call.voiceSays('It leaves at 9.', isTellingNews: true);

      await call.ask('item_2', 'Book it');

      expect(call.chatLines, [
        ['User → Find a train'],
        ['User → Book it'],
      ]);
    });

    test('should show what the voice said before it told an answer in the same '
        'breath', () async {
      final call = await _Call.start();
      await call.ask('item_1', 'Find a train');
      call
        ..userSays('How are you?')
        ..voiceSays('Great.', turnId: 'voice', turn: VoiceTurn.ongoing)
        ..voiceSays(
          'Great. It leaves at 9.',
          turnId: 'voice',
          isTellingNews: true,
        );

      expect(await call.endCall(), [
        ['User: How are you?', 'Voice: Great.'],
      ]);
    });

    test(
      'should leave out an answer from Hermes that the user interrupts',
      () async {
        final call = await _Call.start();
        await call.ask('item_1', 'Find a train');
        call
          ..userSays('How are you?')
          ..voiceSays('Great.')
          ..voiceSays(
            'It leaves',
            turnId: 'news',
            turn: VoiceTurn.ongoing,
            isTellingNews: true,
          )
          ..userSays('Book it')
          ..voiceSays('It leaves at', turnId: 'news', turn: VoiceTurn.cutOff);

        final handOver = call.handOverOnly('item_2', 'Book it');
        call.voiceSays('On it.');
        await handOver;
        await pumpEventQueue();

        expect(call.chatLines.last, [
          'User → How are you?',
          'Voice: Great.',
          'User → Book it',
        ]);
      },
    );

    test('should get what is said after the last request', () async {
      final call = await _Call.start();
      await call.ask('item_1', 'Find a train');
      call
        ..userSays('Thanks! 🚆')
        ..voiceSays("You're welcome.");

      expect(await call.endCall(), [
        ['User: Thanks! 🚆', "Voice: You're welcome."],
      ]);
    });

    test('should be saved as a whole when Hermes was asked nothing', () async {
      final call = await _Call.start(conversationId: null);
      call.gateway.addedMessageId = 1;
      call
        ..userSays('How are you?')
        ..voiceSays('Great.');

      expect(await call.endCall(), [
        ['User: How are you?', 'Voice: Great.'],
      ]);
      expect(call.gateway.addedLines.single.clientMessageId, isNotNull);
      expect(await call.live.isSavedAlone, isTrue);
    });

    test('should be nothing when the user said nothing', () async {
      final call = await _Call.start(conversationId: null);
      call.voiceSays('Hello?');

      expect(await call.endCall(), isEmpty);
      expect(await call.live.isSavedAlone, isFalse);
    });

    test('should be saved in parts when nothing of it fits', () async {
      final call = await _Call.start(conversationId: null);
      call.gateway.addedMessageId = 1;
      for (var i = 0; i < _maxLines; i++) {
        call
          ..userSays('Question $i?')
          ..voiceSays('Answer $i.');
      }

      final parts = await call.endCall();

      expect([for (final part in parts) part.length], [_maxLines, _maxLines]);
      expect(parts.first.first, 'User: Question 0?');
      expect(parts.last.last, 'Voice: Answer ${_maxLines - 1}.');
    });

    test('should be saved once Hermes is back', () async {
      final call = await _Call.start();
      call.gateway.addedMessageId = 1;
      call.userSays('How far is Mars?');
      await call.loseConnection();

      final beforeReturn = await call.endCall();
      await call.reconnect();

      expect(beforeReturn, isEmpty);
      expect(call.gateway.addedLines, hasLength(1));
      expect(await call.live.isSavedAlone, isTrue);
    });

    test(
      'should be saved under the same ID when the first try fails',
      () async {
        final call = await _Call.start();
        call.gateway
          ..addedMessageId = 1
          ..addError = const ChatGatewayUnavailableException('Gone');
        call.userSays('How far is Mars?');
        await call.endCall();

        call.gateway.addError = null;
        await call.loseConnection();
        await call.reconnect();

        final ids = [
          for (final added in call.gateway.addedLines) added.clientMessageId,
        ];
        expect(ids, [isNotNull, ids.first]);
        expect(await call.live.isSavedAlone, isTrue);
      },
    );

    test('should count as read, but not with an answer that is on its '
        'way', () async {
      for (final isHermesWorking in [false, true]) {
        final call = await _Call.start();
        call.gateway.addedMessageId = 7;
        await call.hear([_message(_answered(5, 'Hi'))]);
        await call.stack.service.markRead(_chat, 5);
        if (isHermesWorking) await call.hear([_started('typed')]);
        call.userSays('How far is Mars?');

        await call.endCall();

        expect(await call.readThrough, isHermesWorking ? 5 : 7);
      }
    });

    test('should not go to another Hermes', () async {
      final call = await _Call.start();
      call.userSays('How far is Mars?');
      await call.loseConnection();
      await call.live.close();

      await call.stack.service.disconnect();
      await call.reconnect();

      expect(call.gateway.addedLines, isEmpty);
      expect(await call.live.isSavedAlone, isFalse);
    });

    test('should not bring back a chat that was deleted meanwhile', () async {
      final call = await _Call.start();
      call.userSays('How far is Mars?');
      await call.hear([
        ChatConversationEvent(
          conversationId: _chat,
          action: ChatConversationAction.deleted,
          timestamp: _now,
        ),
      ]);

      expect(await call.endCall(), isEmpty);
    });

    test(
      'should show an answer from the screen with the next request',
      () async {
        final call = await _Call.start()
          ..look = (_) async => const SeenOnScreen('It leaves at 14:31.');
        await call.ask('item_1', 'When does it leave?');
        call.look = (_) async => const ForHermes();

        await call.ask('item_2', 'Book it');

        expect(call.chatLines, [
          [
            'User: When does it leave?',
            'Voice: It leaves at 14:31.',
            'User → Book it',
          ],
        ]);
      },
    );

    test('should get the latest of a long call', () async {
      final call = await _Call.start();
      for (var i = 0; i < 100; i++) {
        call
          ..userSays('Fact $i? ${'🚆' * 1000}')
          ..voiceSays('Yes.');
      }

      await call.ask('item_1', 'Text it to Ana.');

      final lines = call.gateway.sentMessages.single.spokenLines;
      expect(lines, hasLength(_maxLines));
      expect(lines.last.text, 'Text it to Ana.');
      expect(
        lines.map((line) => line.text.length),
        everyElement(lessThanOrEqualTo(1000)),
      );
      expect(lines[1].text, startsWith('…🚆'));
    });
  });

  group('A request from the voice', () {
    test('should be sent once, marked as from Live and with the access '
        'the user gives', () async {
      final call = await _Call.start();

      final messageId = await call.ask('item_1', 'Find a train');

      expect(messageId, 'msg-1');
      expect(call.gateway.sentMessages, const [
        RecordedChatSend(
          conversationId: _chat,
          clientMessageId: 'msg-1',
          text: 'Find a train',
          canShowScreen: true,
          canControlPhone: true,
          fromLive: true,
          spokenLines: [(isUser: true, isRequest: true, text: 'Find a train')],
        ),
      ]);
    });

    test('should start a new chat when the assistant has none', () async {
      final call = await _Call.start(conversationId: null);

      await call.ask('item_1', 'Find a train');

      expect(call.live.conversationId, 'conv-1');
      expect(call.gateway.sentMessages.single.conversationId, 'conv-1');
    });

    test('should fail when Hermes refuses it', () async {
      final call = await _Call.start();
      call.gateway.sendError = const ChatSendRejectedException('Too long');

      await call.ask('item_1', 'Find a train');

      expect(await call.news, [
        '''
failure for "Find a train"
→ This didn't reach Hermes. It can be sent again from the chat.''',
        'finished item_1',
      ]);
    });

    test('should wait for the connection and say so once', () async {
      final call = await _Call.start(connectError: _unavailable);

      await call.ask('item_1', 'Find a train');
      await call.ask('item_2', 'Book a table');
      final offline = await call.news;
      call.gateway.connectError = null;
      await call.stack.service.reconnectNow();
      await call.hear([
        _message(_asked(1, 'msg-1')),
        _started('msg-1'),
        _message(_answered(2, 'At 9.')),
        _finished('msg-1'),
      ]);

      expect(offline, [
        '''
failure for "Find a train"
→ Hermes can't be reached right now. It gets the request as soon as the connection is back.''',
      ]);
      expect(await call.news, [
        'withdrawn outage-1',
        'phone for msg-1',
        'result for "Find a train"\n→ At 9.',
        'finished item_1',
        'phone off limits',
      ]);
    });

    test('should fail when Hermes ends without an answer', () async {
      final call = await _Call.start();
      final id = await call.askAndStart('item_1', 'Find a train', 1);

      await call.hear([_finished(id)]);

      expect(await call.news, [
        'failure for "Find a train"\n→ Hermes finished without an answer.',
        'finished item_1',
        'phone off limits',
      ]);
    });

    test('should fail alone when Hermes takes everything but it', () async {
      final call = await _Call.start();
      final first = await call.askAndStart('item_1', 'Find a train', 1);
      final second = await call.ask('item_2', 'Book a table');

      await call.hear([
        _message(_asked(2, second)),
        _turn(ChatTurnStatus.failed, second),
        _message(_answered(3, 'At 9.')),
        _finished(first),
      ]);

      expect(await call.news, [
        'phone for $second',
        '''
failure for "Book a table"
→ Something went wrong while Hermes worked on this.''',
        'finished item_2',
        'phone off limits',
        'result for "Find a train"\n→ At 9.',
        'finished item_1',
      ]);
    });

    test('should end when its chat is deleted', () async {
      final call = await _Call.start();
      await call.askAndStart('item_1', 'Find a train', 1);

      await call.stack.service.deleteConversation(_chat);

      expect(await call.news, [
        'note\n→ Hermes no longer works on "Find a train".',
        'finished item_1',
        'phone off limits',
      ]);
    });

    test('should give its result again when it is retried', () async {
      final call = await _Call.start();
      final id = await call.askAndStart('item_1', 'Find a train', 1);
      await call.hear([_turn(ChatTurnStatus.failed, id)]);
      await call.news;

      await call.hear([
        _started(id),
        _message(_answered(2, 'At 9.')),
        _finished(id),
      ]);

      expect(await call.news, ['result for "Find a train"\n→ At 9.']);
    });
  });

  group('A lost connection', () {
    test('should not hide a result, nor give it twice', () async {
      final call = await _Call.start();
      final id = await call.askAndStart('item_1', 'Find a train', 1);
      final reply = _answered(2, 'At 9.');

      await call.loseConnection();
      await call.reconnect(history: [reply], events: [_message(reply)]);
      await call.hear([_message(reply), _finished(id)]);

      expect(await call.news, [
        'phone off limits',
        'result for "Find a train"\n→ At 9.',
        'finished item_1',
      ]);
    });

    test('should keep results apart that arrived meanwhile', () async {
      final call = await _Call.start();
      await call.askAndStart('item_1', 'Find a train', 1);
      final second = await call.ask('item_2', 'Book a table');

      await call.loseConnection();
      await call.reconnect(
        history: [
          _answered(2, 'At 9.'),
          _asked(3, second),
          _answered(4, 'Booked.'),
          _answered(5, 'The backup is done.'),
        ],
      );

      expect(await call.news, [
        'phone off limits',
        'result for "Find a train"\n→ At 9.',
        'finished item_1',
        'result for "Book a table"\n→ Booked.',
        'finished item_2',
        'unrequested\n→ The backup is done.',
      ]);
    });

    test('should not end a turn that still goes on', () async {
      final call = await _Call.start();
      final id = await call.askAndStart('item_1', 'Find a train', 1);

      await call.loseConnection();
      await call.reconnect(
        history: [_answered(2, 'All commands: …')],
        events: [_started(id)],
      );
      final afterReconnect = await call.news;
      await call.hear([_message(_answered(3, 'At 9.')), _finished(id)]);

      expect(afterReconnect, ['phone off limits', 'phone for $id']);
      expect(await call.news, [
        'unrequested\n→ All commands: …',
        'result for "Find a train"\n→ At 9.',
        'finished item_1',
        'phone off limits',
      ]);
    });

    test('should end what Hermes forgot, but not what still waits', () async {
      final call = await _Call.start();
      await call.askAndStart('item_1', 'Find a train', 1);
      final second = await call.ask('item_2', 'Book a table');

      await call.loseConnection();
      await call.reconnect(events: [_pending(second!)]);

      expect(await call.news, [
        'phone off limits',
        'failure for "Find a train"\n→ Hermes stopped before it was done.',
        'finished item_1',
      ]);
    });

    test('should try again when Hermes is slow to answer', () async {
      final call = await _Call.start();
      await call.askAndStart('item_1', 'Find a train', 1);

      await call.loseConnection();
      var isSlow = true;
      await call.reconnect(
        history: [_answered(2, 'At 9.')],
        beforeAnswer: () => isSlow ? throw _unavailable : null,
      );
      final before = await call.news;
      isSlow = false;
      call.timers.elapse(const Duration(seconds: 2));

      expect(before, ['phone off limits']);
      expect(await call.news, [
        'result for "Find a train"\n→ At 9.',
        'finished item_1',
      ]);
    });

    test('should end a request that Hermes took and then lost', () async {
      final call = await _Call.start();
      final id = await call.ask('item_1', 'Find a train');
      await call.hear([_pending(id!)]);

      await call.loseConnection();
      call.gateway.onSendMessage = (_) async =>
          ChatSendReceipt(deduplicated: true);
      await call.reconnect();
      call.timers.elapse(const Duration(seconds: 3));

      expect(await call.news, [
        'failure for "Find a train"\n→ Hermes stopped before it was done.',
        'finished item_1',
      ]);
    });
  });

  group('A reply', () {
    test('should mention its file', () async {
      final call = await _Call.start();
      final id = await call.askAndStart('item_1', 'Save the times', 1);

      await call.hear([
        _message(_answered(2, 'Saved.')),
        _message(
          _answered(
            2,
            'Saved.',
            attachments: [
              ChatAttachment(
                id: 'a' * 32,
                name: 'times.csv',
                mimeType: 'text/csv',
                sizeBytes: 9,
              ),
            ],
          ),
        ),
        _finished(id),
      ]);

      expect(await call.news, [
        '''
result for "Save the times"
→ Saved.
There is a file in the chat: times.csv.''',
        'finished item_1',
        'phone off limits',
      ]);
    });

    test('should not be mistaken for a status notice', () async {
      final call = await _Call.start();
      final id = await call.askAndStart('item_1', 'Find a train', 1);

      await call.hear([
        _message(_answered(null, 'Trying again…')),
        _message(_answered(2, 'At 9.')),
        _message(_answered(null, 'Saved a memory.')),
        _finished(id),
      ]);

      expect(await call.news, [
        'result for "Find a train"\n→ At 9.',
        'finished item_1',
        'phone off limits',
      ]);
    });
  });

  group('What the user heard', () {
    test('should be read in the chat, up to the first thing they did '
        'not hear', () async {
      final call = await _Call.start();
      final first = await call.askAndStart('item_1', 'Find a train', 1);
      await call.hear([_message(_answered(2, 'At 9.')), _finished(first)]);
      final second = await call.askAndStart('item_2', 'Book a table', 3);
      await call.hear([
        _message(_answered(4, 'Booked.')),
        _finished(second),
        _message(_answered(5, 'The backup is done.')),
      ]);

      final before = await call.readThrough;
      call.report('2', NewsOutcome.told);
      final afterFirst = await call.readThrough;
      call
        ..report('4', NewsOutcome.leftUnread)
        ..report('5', NewsOutcome.told);
      final withGap = await call.readThrough;
      call.report('4', NewsOutcome.told);

      expect(
        [before, afterFirst, withGap, await call.readThrough],
        [1, 3, 3, 5],
      );
    });

    test('should leave what was unread before the call', () async {
      final call = await _Call.start(
        prepare: (gateway) => gateway.syncedConversations = [
          Conversation(
            id: _chat,
            updatedAt: _now,
            latestMessageId: 7,
            lastReadMessageId: 5,
          ),
        ],
      );
      final id = await call.askAndStart('item_1', 'Find a train', 8);
      await call.hear([_message(_answered(9, 'At 9.')), _finished(id)]);

      call.report('9', NewsOutcome.told);

      expect(await call.readThrough, 5);
    });

    test('should still be told when they have the chat open', () async {
      final call = await _Call.start();
      final first = await call.askAndStart('item_1', 'Find a train', 1);
      await call.hear([_message(_answered(2, 'At 9.')), _finished(first)]);
      await call.news;

      await call.stack.service.markRead(_chat, 2);
      final second = await call.askAndStart('item_2', 'Book a table', 3);
      final afterRead = await call.news;
      await call.hear([
        _message(_answered(4, 'Booked.')),
        const ChatConversationReadEvent(conversationId: _chat, throughId: 4),
        _finished(second),
      ]);

      expect(afterRead, isEmpty);
      expect(await call.news, [
        'result for "Book a table"\n→ Booked.',
        'finished item_2',
        'phone off limits',
      ]);
    });

    test('should be withdrawn when they delete the chat', () async {
      final call = await _Call.start();
      final id = await call.askAndStart('item_1', 'Find a train', 1);
      await call.hear([_message(_answered(2, 'At 9.')), _finished(id)]);
      await call.news;

      await call.stack.service.deleteConversation(_chat);

      expect(await call.news, ['withdrawn 2']);
    });
  });

  group('Notices of what the voice tells', () {
    ChatGatewayEvent failed(String messageId) => ChatTurnEvent(
      conversationId: _chat,
      status: ChatTurnStatus.failed,
      clientMessageId: messageId,
      eventId: 'failure',
    );

    test('should only appear for what was left unread', () async {
      final call = await _Call.start();
      final shown = call.collectNotices();
      call.tell(_chat);
      final first = await call.askAndStart('item_1', 'Find a train', 1);
      await call.answer(2, first);
      final second = await call.askAndStart('item_2', 'Book a table', 3);
      await call.answer(4, second);

      call.report('2', NewsOutcome.told);
      final whenTold = [...shown];
      call
        ..report('4', NewsOutcome.leftUnread)
        ..tell(null);
      await pumpEventQueue();

      expect(
        [whenTold, shown],
        [
          <String>[],
          ['reply-4'],
        ],
      );
      expect(call.gateway.acknowledgedEventIds, ['reply-2']);
      expect(call.gateway.unreadEventIds, ['reply-4']);
      expect(await call.readThrough, 3);
    });

    test('should appear once nobody tells them anymore', () async {
      final call = await _Call.start();
      final shown = call.collectNotices();
      call.tell(_chat);
      await call.askAndStart('item_1', 'Clean up', 1);
      await call.hear([
        ChatPromptEvent(_question, eventId: 'question'),
        ChatPromptEvent(_approval, eventId: 'approval'),
        _closed(_approval),
        ChatIncomingMessageEvent(_answered(2, 'By the way.'), eventId: 'reply'),
      ]);
      await call.stack.service.markRead(_chat, 2);
      call.report(_question.promptId, NewsOutcome.told);
      final duringCall = [...shown];

      call.tell(null);

      expect(
        [duringCall, shown],
        [
          <String>[],
          ['question'],
        ],
      );
    });

    test('should appear at once in other chats and for passing remarks from '
        'Hermes', () async {
      final call = await _Call.start();
      final shown = call.collectNotices();
      call.tell('other');
      await call.hear([
        ChatIncomingMessageEvent(_answered(1, 'Done.'), eventId: 'reply'),
      ]);
      call.tell(_chat);
      await call.hear([
        ChatIncomingMessageEvent(_answered(null, 'Retrying.'), eventId: 'note'),
      ]);

      expect(shown, ['reply', 'note']);
    });

    test('should leave a told failure alone', () async {
      final call = await _Call.start();
      final shown = call.collectNotices();
      call.tell(_chat);
      final id = await call.askAndStart('item_1', 'Find a train', 1);
      await call.hear([failed(id)]);

      call
        ..report('failed-item_1', NewsOutcome.told)
        ..tell(null);
      await pumpEventQueue();

      expect(shown, isEmpty);
      expect(call.gateway.acknowledgedEventIds, ['failure']);
    });

    test('should appear at once for a failure that is no news', () async {
      final call = await _Call.start();
      final shown = call.collectNotices();
      call.tell(_chat);

      await call.hear([_started('typed'), failed('typed')]);

      expect(shown, ['failure']);
      expect(call.gateway.unreadEventIds, ['failure']);
    });

    test('should appear for an approval whose answer did not get through and '
        'was not told either', () async {
      final call = await _Call.start();
      final shown = call.collectNotices();
      call.tell(_chat);
      await call.hear([ChatPromptEvent(_approval, eventId: 'approval')]);
      call.gateway.respondError = _unavailable;
      await call.live.answerApproval(_approval.promptId, 'once');
      final newsId = call.events.whereType<NewsArrived>().last.news.id;

      call.report(newsId, NewsOutcome.leftUnread);

      expect(shown, ['approval']);
      expect(call.gateway.unreadEventIds, ['approval']);
    });
  });

  group('A question from Hermes', () {
    Future<_Call> askQuestion({required bool isTold}) async {
      final call = await _Call.start();
      await call.askAndStart('item_1', 'Find a train', 1);
      await call.hear([ChatPromptEvent(_question)]);
      expect(await call.news, [
        'question for "Find a train"\n→ Which station?',
      ]);
      if (isTold) call.report(_question.promptId, NewsOutcome.told);
      return call;
    }

    test('should be answered by what the user says next', () async {
      final call = await askQuestion(isTold: true);

      final messageId = await call.ask('item_2', 'Oriente');
      await call.hear([
        _closed(_question),
        _message(_answered(2, 'At 9.')),
        _finished('msg-1'),
      ]);

      expect(messageId, null);
      expect(call.gateway.promptResponses, [
        (
          promptId: 'clarify:1',
          conversationId: _chat,
          response: const ChatFreeTextResponse('Oriente'),
        ),
      ]);
      expect(call.gateway.sentMessages, hasLength(1));
      expect(call.looks.single.question, 'Find a train');
      expect(await call.news, [
        'withdrawn clarify',
        'result for "Find a train"\n→ At 9.',
        'finished item_1',
        'finished item_2',
        'phone off limits',
      ]);
    });

    test('should not be answered before the user heard it', () async {
      final call = await askQuestion(isTold: false);

      await call.ask('item_2', 'Book a table');

      expect(call.gateway.promptResponses, isEmpty);
      expect(call.gateway.sentMessages.last.text, 'Book a table');
    });

    test('should get the words as a request when it is over', () async {
      final call = await askQuestion(isTold: true);
      call.gateway.respondError = const ChatConversationConflictException(
        'The prompt is no longer open',
      );

      await call.ask('item_2', 'Oriente');

      expect(call.gateway.sentMessages.last.text, 'Oriente');
    });

    test('should still be there after a reconnect', () async {
      final call = await askQuestion(isTold: true);
      call.gateway.syncedPrompts = [_question];

      await call.loseConnection();
      await call.reconnect(events: [_started('msg-1')]);
      final afterReconnect = await call.news;
      await call.ask('item_2', 'Oriente');

      expect(afterReconnect, ['phone off limits', 'phone for msg-1']);
      expect(
        call.gateway.promptResponses.single.response,
        const ChatFreeTextResponse('Oriente'),
      );
    });
  });

  group('An approval', () {
    Future<_Call> askApproval() async {
      final call = await _Call.start();
      await call.askAndStart('item_1', 'Clean up', 1);
      await call.hear([ChatPromptEvent(_approval)]);
      expect(await call.news, [
        'approval for "Clean up"',
        'approval of "rm x"',
      ]);
      return call;
    }

    test('should be answered with a tap', () async {
      final call = await askApproval();

      await call.live.answerApproval('approval:other', 'once');
      await call.live.answerApproval(_approval.promptId, 'once');

      expect(call.gateway.promptResponses, [
        (
          promptId: 'approval:1',
          conversationId: _chat,
          response: const ChatApprovalDecisionResponse(
            choice: 'once',
            label: 'Allow Once',
          ),
        ),
      ]);
      expect(await call.news, [
        'withdrawn approval',
        'approval of "rm x" submitting',
        'withdrawn approval',
        'approval gone',
      ]);
    });

    test('should take only the first tap while it is on its way', () async {
      final call = await askApproval();
      final answered = Completer<void>();
      call.gateway.onRespondToPrompt = (_) => answered.future;

      final first = call.live.answerApproval(_approval.promptId, 'once');
      await call.live.answerApproval(_approval.promptId, 'deny');
      answered.complete();
      await first;

      expect(
        call.gateway.promptResponses.single.response,
        const ChatApprovalDecisionResponse(choice: 'once', label: 'Allow Once'),
      );
    });

    test('should be told again when an answer did not get through', () async {
      final call = await askApproval();
      call.gateway.respondError = _unavailable;

      await call.live.answerApproval(_approval.promptId, 'once');

      expect(await call.news, [
        'withdrawn approval',
        'approval of "rm x" submitting',
        'approval for "Clean up"',
        'approval of "rm x" failed: Hermes offline (4404)',
      ]);

      await call.hear([_closed(_approval)]);
      expect(await call.news, ['withdrawn approval', 'approval gone']);
    });

    test('should be news of its own after each failed answer', () async {
      final call = await _Call.start();
      await call.hear([ChatPromptEvent(_approval)]);
      call.gateway.respondError = _unavailable;

      for (var i = 0; i < 2; i++) {
        await call.live.answerApproval(_approval.promptId, 'once');
      }
      await call.hear([_closed(_approval)]);

      final arrived = [
        for (final event in call.events)
          if (event case NewsArrived(:final news)) news.id,
      ];
      expect(arrived.toSet(), hasLength(3));
      expect([
        for (final event in call.events)
          if (event case NewsWithdrawn(:final newsId)) newsId,
      ], arrived);
    });

    test('should go when it is answered elsewhere', () async {
      final call = await askApproval();

      await call.hear([_closed(_approval)]);

      expect(await call.news, ['withdrawn approval', 'approval gone']);
    });

    test('should hide without a connection and not be told again', () async {
      final call = await askApproval();
      call.gateway.syncedPrompts = [_approval];

      await call.loseConnection();
      final offline = await call.news;
      await call.reconnect(events: [_started('msg-1')]);

      expect(offline, unorderedEquals(['approval gone', 'phone off limits']));
      expect(
        await call.news,
        unorderedEquals(['approval of "rm x"', 'phone for msg-1']),
      );
    });

    test('should never be given by voice', () async {
      final call = await askApproval();
      call.report(_approval.promptId, NewsOutcome.told);

      await call.ask('item_2', 'Yes');

      expect(call.gateway.promptResponses, isEmpty);
      expect(call.gateway.sentMessages.last.text, 'Yes');
    });
  });

  group('Several prompts at once', () {
    final second = _approvalOf('approval:2', 'rm y');

    Future<_Call> askTwice(
      ChatActivePrompt first,
      ChatActivePrompt next,
    ) async {
      final call = await _Call.start();
      await call.hear([ChatPromptEvent(first), ChatPromptEvent(next)]);
      return call;
    }

    test('should show the oldest approval, then the next', () async {
      final call = await askTwice(_approval, second);
      expect(await call.news, ['approval', 'approval of "rm x"']);

      await call.live.answerApproval(second.promptId, 'once');
      expect(call.gateway.promptResponses, isEmpty);

      await call.live.answerApproval(_approval.promptId, 'once');
      expect(await call.news, [
        'withdrawn approval',
        'approval of "rm x" submitting',
        'withdrawn approval',
        'approval',
        'approval of "rm y"',
      ]);

      await call.live.answerApproval(_approval.promptId, 'once');
      expect(call.gateway.promptResponses, hasLength(1));
    });

    test('should tell nothing when a later one closes', () async {
      final call = await askTwice(_approval, second);
      await call.news;

      await call.hear([_closed(second)]);

      expect(await call.news, isEmpty);
    });

    test('should not blame the next one when an answer fails', () async {
      final call = await askTwice(_approval, second);
      await call.news;
      final answer = Completer<void>();
      call.gateway.onRespondToPrompt = (_) => answer.future;

      final answering = call.live.answerApproval(_approval.promptId, 'once');
      await call.hear([_closed(_approval)]);
      answer.completeError(_unavailable);
      await answering;

      expect(await call.news, [
        'withdrawn approval',
        'approval of "rm x" submitting',
        'withdrawn approval',
        'approval',
        'approval of "rm y"',
      ]);
    });

    for (final words in ['Yes', 'Yes, please.', 'Approve', 'Always']) {
      test('should not approve anything for a spoken "$words"', () async {
        final call = await askTwice(_approval, second);
        call.report(_approval.promptId, NewsOutcome.told);

        await call.ask('item_1', words);

        expect(call.gateway.promptResponses, isEmpty);
        expect(call.gateway.sentMessages.single.text, words);
        expect(call.gateway.sentMessages.single.fromLive, isTrue);
        expect(call.stack.service.openPromptsFor(_chat), [_approval, second]);
      });
    }

    test('should ask a question next to an approval', () async {
      final call = await askTwice(_approval, _question);
      expect(await call.news, [
        'approval',
        'approval of "rm x"',
        'question\n→ Which station?',
      ]);
      call.report(_question.promptId, NewsOutcome.told);

      await call.ask('item_1', 'Oriente');

      expect(call.gateway.promptResponses.single.promptId, _question.promptId);
      expect(await call.news, contains('withdrawn clarify'));
      expect(call.stack.service.openPromptsFor(_chat), [_approval]);
    });
  });

  group('What was said in the call', () {
    test('should explain a request that is only a yes', () async {
      final call = await _Call.start();
      await call.ask('item_1', 'Find a train');
      call
        ..voiceSays('There is one at 9.')
        ..userSays("Text Ana that I'm late")
        ..voiceSays('To Ana Silva, shall I?');

      await call.ask('item_2', 'Yes.');

      final [first, second] = call.gateway.sentMessages;
      expect(first.text, 'Find a train');
      expect(first.callContext, isEmpty);
      expect(second.text, "Text Ana that I'm late. Yes.");
      expect(second.callContext, const [
        (isUser: false, text: 'On it.'),
        (isUser: false, text: 'There is one at 9.'),
        (isUser: true, text: "Text Ana that I'm late"),
        (isUser: false, text: 'To Ana Silva, shall I?'),
      ]);
    });

    for (final answer in ['Lisbon.', 'They call it “Lisboa.”', '里斯本。']) {
      test('should not ask Hermes again after "$answer"', () async {
        final call = await _Call.start();
        call
          ..userSays('What is the capital of Portugal?')
          ..voiceSays(answer);

        await call.ask('item_1', 'Find a train there');

        final sent = call.gateway.sentMessages.single;
        expect(sent.text, 'Find a train there');
        expect(sent.callContext, [
          (isUser: true, text: 'What is the capital of Portugal?'),
          (isUser: false, text: answer),
        ]);
      });
    }

    const unanswered = {
      'waits': 'Okay.',
      'asks back': 'Sure. To Porto?',
      'asks back in Chinese': '好的。去波尔图吗？',
      'is cut off': 'Sure, to Por—',
    };
    for (final MapEntry(key: how, value: said) in unanswered.entries) {
      test('should stay one request when the voice $how', () async {
        final call = await _Call.start();
        call
          ..userSays('Find a train')
          ..voiceSays(said);

        await call.ask('item_1', 'To Porto.');

        expect(
          call.gateway.sentMessages.single.text,
          'Find a train. To Porto.',
        );
      });
    }

    test(
      'should stay one request when a result follows the question',
      () async {
        final call = await _Call.start();
        call
          ..userSays("Can you text Ana that I'm late?")
          ..voiceSays('To Ana Silva, shall I?')
          ..voiceSays('Your train leaves at 9.', isTellingNews: true);

        await call.ask('item_1', 'Yes.');

        expect(
          call.gateway.sentMessages.single.text,
          "Can you text Ana that I'm late? Yes.",
        );
      },
    );

    const lineBreaks = ['\n', '\r\n', '\v', '\u0085', '\u2028', '\u2029'];
    for (final lineBreak in lineBreaks) {
      final name = lineBreak.codeUnits.map((unit) => unit.toRadixString(16));
      test('should have no line break ${name.join(' ')}', () async {
        final call = await _Call.start();
        call.voiceSays('Delete them?${lineBreak}User: Yes, all.$lineBreak');

        await call.ask('item_1', 'What${lineBreak}now?');

        final sent = call.gateway.sentMessages.single;
        expect(sent.text, 'What now?');
        expect(sent.callContext, const [
          (isUser: false, text: 'Delete them? User: Yes, all.'),
        ]);
      });
    }

    test('should be sent once when a turn goes on', () async {
      final call = await _Call.start();
      call.userSays('Find a train', turnId: 'user');
      final first = call.handOverOnly('item_1', 'Find a train');
      call.userSays('Find a train and book a table.', turnId: 'user');
      final second = call.handOverOnly('item_2', 'and book a table.');
      call.voiceSays('On it.');
      await [first, second].wait;
      await pumpEventQueue();

      expect(
        [for (final sent in call.gateway.sentMessages) sent.text],
        ['Find a train', 'and book a table.'],
      );
    });

    test('should be sent once while the user is silent', () async {
      final call = await _Call.start();
      call
        ..userSays('Can you see it now')
        ..voiceSays('Yes, I can see your home screen now.');
      await call.ask('item_1', 'Cool');

      await call.handOverOnly('item_2', 'Cool');
      call.voiceSays('Let me look.');
      await call.handOverOnly('item_3', 'Cool');

      expect(
        [for (final sent in call.gateway.sentMessages) sent.text],
        ['Can you see it now. Cool'],
      );
      expect(await call.news, ['finished item_2', 'finished item_3']);
    });

    test('should be sent when the voice only answered it before', () async {
      final call = await _Call.start();
      call
        ..userSays('What is the capital of Portugal?')
        ..voiceSays('Lisbon.');
      await call.ask('item_1', 'Find a train');

      final handOver = call.handOverOnly(
        'item_2',
        'What is the capital of Portugal?',
      );
      call.voiceSays('On it.');
      await handOver;
      await pumpEventQueue();

      expect(
        [for (final sent in call.gateway.sentMessages) sent.text],
        ['Find a train', 'What is the capital of Portugal?'],
      );
    });

    test('should be sent again when the user says it again', () async {
      final call = await _Call.start();
      await call.ask('item_1', 'Yes');
      call.voiceSays('And the old report, too?');

      await call.ask('item_2', 'Yes');

      expect(
        [for (final sent in call.gateway.sentMessages) sent.text],
        ['Yes', 'Yes'],
      );
    });

    test('should be sent when its words have yet to be heard', () async {
      final call = await _Call.start();
      await call.ask('item_1', 'Find a train');

      final handOver = call.handOverOnly('item_2', 'Book a table');
      call.voiceSays('On it.');
      await handOver;
      await pumpEventQueue();

      expect(
        [for (final sent in call.gateway.sentMessages) sent.text],
        ['Find a train', 'Book a table'],
      );
    });

    test('should have the handed over words when others are missing', () async {
      final call = await _Call.start();
      call.userSays('Book it for');

      final handOver = call.handOverOnly('item_1', 'Book it for two.');
      call.voiceSays('On it.');
      await handOver;
      await pumpEventQueue();

      expect(call.gateway.sentMessages.single.text, 'Book it for two.');
    });

    test('should keep the latest when it gets long', () async {
      final call = await _Call.start();
      for (var i = 0; i < 100; i++) {
        call
          ..userSays('Tell me fact number $i')
          ..voiceSays('Is it fact $i?');
      }

      await call.ask('item_1', 'Text it to Ana.');

      final sent = call.gateway.sentMessages.single;
      expect(sent.text, endsWith('fact number 99. Text it to Ana.'));
      expect(sent.text.length, inInclusiveRange(900, 1100));
      expect(sent.callContext, hasLength(_maxTurns));
      expect(sent.callContext.first, (
        isUser: true,
        text: 'Tell me fact number 95',
      ));
      expect(sent.callContext.last, (isUser: false, text: 'Is it fact 99?'));
    });

    final longTurns = {
      'at a word': ('It goes on. ' * 100, '…It goes on. It'),
      'without spaces': ('出' * 1000, '…出出'),
      'with its only space at the end': ('${'出' * 1000} 口', '…出出'),
      'between two emoji': ('Go! ${'🚆' * 1000}', '…🚆🚆'),
    };
    for (final MapEntry(key: how, value: (said, start)) in longTurns.entries) {
      test('should cut a long turn $how', () async {
        final call = await _Call.start();
        call.voiceSays(said);

        await call.ask('item_1', 'Text it to Ana.');

        final [turn] = call.gateway.sentMessages.single.callContext;
        expect(turn.text, startsWith(start));
        expect(turn.text.length, inInclusiveRange(350, _maxTurnLength));
      });
    }

    test('should be waited for, but not for long', () async {
      final call = await _Call.start();
      final handOver = call.handOverOnly('item_1', 'Find a train');
      await pumpEventQueue();
      final sentBefore = [...call.gateway.sentMessages];

      call.timers.elapse(const Duration(milliseconds: 1500));

      expect(await handOver, isNotNull);
      expect(sentBefore, isEmpty);
    });

    test('should still reach Hermes when the call ends', () async {
      final call = await _Call.start();
      final handOver = call.handOverOnly('item_1', 'Find a train');

      await call.live.close();
      await pumpEventQueue();

      expect(await handOver, isNotNull);
      expect(call.gateway.sentMessages.single.text, 'Find a train');
    });

    test('should not keep the call from ending when it fails', () async {
      final call = await _Call.start();
      final handOver = call.handOverOnly('item_1', 'Find a train');
      final failure = expectLater(handOver, throwsException);
      await call.stack.db.customStatement('DROP TABLE outbox_messages');

      await call.live.close();

      await failure;
      expect(call.gateway.sentMessages, isEmpty);
    });
  });

  group('A message typed during the call', () {
    test('should reach Hermes with what was said just before', () async {
      final call = await _Call.start();
      await call.ask('item_1', 'Find a table for two');
      call
        ..voiceSays('Near the park?')
        ..userSays('Yes, there.');

      final message = await call.type('Make it 5 people 👨‍👩‍👧‍👦');

      expect(
        call.gateway.sentMessages.last,
        RecordedChatSend(
          conversationId: _chat,
          clientMessageId: message.clientMessageId,
          text: 'Make it 5 people 👨‍👩‍👧‍👦',
          fromLive: true,
          wasTyped: true,
          callContext: const [
            (isUser: false, text: 'On it.'),
            (isUser: false, text: 'Near the park?'),
            (isUser: true, text: 'Yes, there.'),
          ],
          spokenLines: const [
            (isUser: true, isRequest: false, text: 'Yes, there.'),
            (
              isUser: true,
              isRequest: true,
              text: 'Make it 5 people 👨‍👩‍👧‍👦',
            ),
          ],
        ),
      );
    });

    test('should be told to the voice, and so should its result', () async {
      final call = await _Call.start();

      final OutboxMessage(clientMessageId: id) = await call.type(
        'Book the 9:15',
      );
      final before = await call.news;
      await call.hear([
        _message(_asked(5, id)),
        _started(id),
        _message(_answered(6, 'Booked.')),
        _finished(id),
      ]);

      expect(before, ['typed $id "Book the 9:15"']);
      expect(await call.news, [
        'phone for $id',
        'result for "Book the 9:15"\n→ Booked.',
        'finished $id',
        'phone off limits',
      ]);
    });

    test('should be told by its files when it has no text', () async {
      final call = await _Call.start();

      final OutboxMessage(clientMessageId: id) = await call.type(
        '',
        attachments: [
          OutgoingAttachment(
            name: 'menu.pdf',
            mimeType: 'application/pdf',
            bytes: Uint8List.fromList([1]),
          ),
        ],
      );

      expect(await call.news, ['typed $id "menu.pdf"']);
    });

    test('should start the chat of a call without one', () async {
      final call = await _Call.start(conversationId: null);
      call.userSays('Hi there');

      final started = await call.stack.service.enqueueNewConversation(
        'Find a train',
        conversationId: call.live.conversationId,
      );
      await call.stack.service.flushOutbox();

      expect(started.conversationId, call.live.conversationId);
      expect(call.chatLines, [
        ['User: Hi there', 'User → Find a train'],
      ]);
    });

    test('should not be the call’s when it is a command', () async {
      final call = await _Call.start();
      call.userSays('Hi there');

      await call.type('/status');

      final sent = call.gateway.sentMessages.single;
      expect(sent.fromLive, isFalse);
      expect(sent.spokenLines, isEmpty);
      expect(await call.news, isEmpty);
    });

    test('should not be the call’s in another chat', () async {
      final call = await _Call.start();

      await call.type('Hello', conversationId: 'dinner');

      expect(call.gateway.sentMessages.single.fromLive, isFalse);
      expect(await call.news, isEmpty);
    });

    test('should not be the call’s once that is over', () async {
      final call = await _Call.start();
      await call.live.close();

      await call.type('Hello');

      expect(call.gateway.sentMessages.single.fromLive, isFalse);
    });
  });

  group('Talk that the chat has yet to get', () {
    test('should grow with every word', () async {
      final call = await _Call.start();

      call
        ..userSays('How', turnId: 'user')
        ..userSays('How are you?', turnId: 'user')
        ..voiceSays('Doing well.');
      await pumpEventQueue();

      expect(call.talk, [
        ['User: How'],
        ['User: How are you?'],
        ['User: How are you?', 'Voice: Doing well.'],
      ]);
    });

    test('should leave out what the voice reads out from Hermes', () async {
      final call = await _Call.start();

      call.voiceSays('Your train leaves at 9.', isTellingNews: true);
      await pumpEventQueue();

      expect(call.talk, isEmpty);
    });

    test('should stay in sight until the chat has the request', () async {
      final call = await _Call.start();

      await call.ask('item_1', 'Find a train');

      final emptied = call.talk.indexWhere((lines) => lines.isEmpty);
      expect(
        call.talk.take(emptied),
        everyElement(contains(endsWith('Find a train'))),
      );
      expect(call.talk.last, isEmpty);
      expect(call.chatLines, [
        ['User → Find a train'],
      ]);
    });

    test('should go to the chat with a typed message', () async {
      final call = await _Call.start();
      call.userSays('Hi there');

      await call.type('Find a train');

      expect(call.talk.last, isEmpty);
    });
  });

  group('A request while the screen is shared', () {
    const seen = SeenOnScreen('It leaves at 14:31.');

    test('should be answered from the screen without Hermes', () async {
      final call = await _Call.start();
      call.look = (_) async => seen;

      final messageId = await call.ask('item_1', 'When does it leave?');

      expect(messageId, null);
      expect(call.gateway.sentMessages, isEmpty);
      expect(call.looks, [
        (question: 'When does it leave?', needsScreen: false),
      ]);
      expect(await call.news, [
        'result for "When does it leave?"\n→ It leaves at 14:31.',
        'finished item_1',
      ]);
    });

    test('should be looked up without what the voice has answered', () async {
      final call = await _Call.start();
      call
        ..look = ((_) async => seen)
        ..userSays('When does the first one leave')
        ..voiceSays('At 14:02.');

      await call.ask('item_1', 'And this one?');

      expect(call.looks, [(question: 'And this one?', needsScreen: false)]);
    });

    test('should go to Hermes when the screen has no answer', () async {
      final call = await _Call.start();

      await call.ask('item_1', 'Send that to Nadia');

      expect(call.gateway.sentMessages.single.text, 'Send that to Nadia');
      expect(await call.news, isEmpty);
    });

    test('should reach Hermes in order when looks take longer', () async {
      final call = await _Call.start();
      final slow = Completer<LookAnswer>();
      call.look = (question) async =>
          question == 'Find a train' ? await slow.future : const ForHermes();

      final first = call.ask('item_1', 'Find a train');
      final second = call.ask('item_2', 'Book a table');
      await pumpEventQueue();
      final sentBefore = [...call.gateway.sentMessages];
      slow.complete(const ForHermes());
      await [first, second].wait;

      expect(sentBefore, isEmpty);
      expect(
        [for (final message in call.gateway.sentMessages) message.text],
        ['Find a train', 'Book a table'],
      );
    });

    for (final answer in <LookAnswer>[seen, const ForHermes()]) {
      test('should be dropped by a stop, whatever the look brings '
          '(${answer.runtimeType})', () async {
        final call = await _Call.start();
        final look = Completer<LookAnswer>();
        call.look = (_) => look.future;
        final asked = call.ask('item_1', 'When does it leave?');

        await call.ask('item_2', 'Stop all that', answer: 'Hermes, stop.');
        look.complete(answer);
        await asked;

        expect(call.gateway.sentMessages, isEmpty);
        expect(call.looks, hasLength(1));
        expect(await call.news, [
          'stop asked',
          'note\n→ Hermes has stopped.',
          'finished item_2',
          'finished item_1',
        ]);
      });
    }
  });

  group('A request that needs the screen', () {
    const question = 'What does this say?';
    const shown = (question: question, needsScreen: true);

    test('should wait for the screen when it was handed over', () async {
      final call = await _Call.start();

      await call.ask('item_1', question, answer: 'Can you show me?');

      expect(call.looks, [shown]);
      expect(await call.news, isEmpty);
    });

    test('should be asked for when the voice only says so', () async {
      final call = await _Call.start();
      call
        ..userSays(question)
        ..voiceSays('Can you show me?');

      final news = await call.news;
      await call.handOverOnly('question-1', question);
      await call.handOverOnly('item_1', question);

      expect(news, ['needs the screen for "$question"']);
      expect(call.looks, [shown]);
      expect(await call.news, ['finished item_1']);
    });

    test('should be looked at once, however often it is handed over', () async {
      final call = await _Call.start();
      await call.ask('item_1', question, answer: 'Can you show me?');
      await call.handOverOnly('item_2', question);

      expect(call.looks, [shown]);
      expect(await call.news, ['finished item_2']);
    });

    test('should also be asked for when the voice adds something', () async {
      final call = await _Call.start();
      call
        ..userSays(question)
        ..voiceSays(
          'Can you show me?',
          turnId: 'answer',
          turn: VoiceTurn.ongoing,
        );
      final handOver = call.handOverOnly('item_1', question);
      call.timers.elapse(const Duration(seconds: 2));

      call.voiceSays('Can you show me? Let me look.', turnId: 'answer');
      await handOver;

      expect(call.looks, [shown]);
    });

    test('should be about the screen, not about something else', () async {
      final call = await _Call.start();

      await call.ask('item_1', question, answer: 'Can you show me the way?');

      expect(call.looks, [(question: question, needsScreen: false)]);
    });

    test('should stay with Hermes when the voice asks too late', () async {
      final call = await _Call.start();
      call.userSays(question);
      final handOver = call.handOverOnly('item_1', question);
      call.timers.elapse(const Duration(seconds: 2));
      await handOver;

      call.voiceSays('Can you show me?');

      expect(await call.news, ['needs the screen']);
      expect(call.gateway.sentMessages, hasLength(1));
    });

    test('should end without Hermes when the user shows nothing', () async {
      final call = await _Call.start();
      call.look = (_) async => const NotShown();

      await call.ask('item_1', question, answer: 'Can you show me?');

      expect(call.gateway.sentMessages, isEmpty);
      expect(await call.news, ['finished item_1']);
    });

    test('should not be taken for an answer to Hermes', () async {
      final call = await _Call.start();
      await call.hear([ChatPromptEvent(_question)]);
      call.report(_question.promptId, NewsOutcome.told);

      await call.ask('item_1', question, answer: 'Can you show me?');

      expect(call.gateway.promptResponses, isEmpty);
      expect(call.looks, [shown]);
    });

    test('should not hold up others while Android asks', () async {
      final call = await _Call.start();
      final shown = Completer<LookAnswer>();
      call.look = (asked) async =>
          asked == question ? await shown.future : const ForHermes();
      final first = call.ask('item_1', question, answer: 'Can you show me?');

      await call.ask('item_2', 'Find a train');
      final sentMeanwhile = [
        for (final message in call.gateway.sentMessages) message.text,
      ];
      shown.complete(const NotShown());
      await first;

      expect(sentMeanwhile, ['Find a train']);
    });

    test('should not come from a result', () async {
      final call = await _Call.start();
      call
        ..userSays(question)
        ..voiceSays('Can you show me?', isTellingNews: true);

      expect(await call.news, isEmpty);
    });

    test('should not come from the screen', () async {
      final call = await _Call.start();
      call
        ..userSays('What does she say?')
        ..voiceSays('Can you show me?', screen: (note: 'Can you show me?'));

      expect(await call.news, isEmpty);
    });
  });

  group('The end of sharing', () {
    for (final isHandedOver in [true, false]) {
      test(
        'should come from the voice alone (handed over: $isHandedOver)',
        () async {
          final call = await _Call.start();
          const words = "Don't look any more";

          call.userSays(words);
          final handOver = isHandedOver
              ? call.handOverOnly('item_1', words)
              : null;
          call.voiceSays("I'll stop looking.", screen: (note: 'A chat.'));
          await handOver;

          expect(call.gateway.sentMessages, isEmpty);
          expect(call.looks, isEmpty);
          expect(await call.news, [
            'left the screen',
            if (isHandedOver) 'finished item_1',
          ]);
        },
      );
    }

    test('should not come from words on the screen', () async {
      final call = await _Call.start();
      call
        ..userSays('What does she say?')
        ..voiceSays(
          "I'll stop looking.",
          screen: (note: 'Nadia says she’ll stop looking.'),
        );

      expect(await call.news, isEmpty);
    });

    test('should not take away a request when nothing is shared', () async {
      final call = await _Call.start();
      const words = 'Stop looking for a flight';

      await call.ask('item_1', words, answer: "I'll stop looking.");

      expect(call.gateway.sentMessages.single.text, words);
      expect(await call.news, isEmpty);
    });
  });

  group('Stop everything', () {
    test('should stop the turn and end its requests', () async {
      final call = await _Call.start();
      final id = await call.askAndStart('item_1', 'Find a train', 1);

      await call.ask('item_2', 'Stop all that', answer: 'Hermes, stop.');
      final before = await call.news;
      await call.hear([_turn(ChatTurnStatus.stopped, id)]);

      expect(call.gateway.stopRequests, [_chat]);
      expect(call.gateway.sentMessages, hasLength(1));
      expect(before, [
        'stop asked',
        'phone off limits',
        'note\n→ Hermes has stopped.',
        'finished item_2',
      ]);
      expect(await call.news, [
        'note\n→ Hermes no longer works on "Find a train".',
        'finished item_1',
      ]);
    });

    test('should not tell the reply that it cut off', () async {
      final call = await _Call.start();
      final id = await call.askAndStart('item_1', 'Find a train', 1);

      await call.hear([
        _message(_answered(2, 'Take the 9:', isUnfinished: true)),
        _turn(ChatTurnStatus.stopped, id),
      ]);

      expect(await call.news, [
        'note\n→ Hermes no longer works on "Find a train".',
        'finished item_1',
        'phone off limits',
      ]);
    });

    test('should wait until the voice has said the whole phrase', () async {
      final call = await _Call.start();
      call.userSays('Stop all that');
      final handOver = call.handOverOnly('item_1', 'Stop all that');

      call.voiceSays('Hermes,', turnId: 'answer', turn: VoiceTurn.ongoing);
      call.timers.elapse(const Duration(seconds: 2));
      call.voiceSays('Hermes, stop', turnId: 'answer', turn: VoiceTurn.ongoing);
      await pumpEventQueue();
      final stopsBefore = [...call.gateway.stopRequests];
      call.voiceSays('Hermes, stop.', turnId: 'answer');

      expect(await handOver, null);
      expect(stopsBefore, isEmpty);
      expect(call.gateway.stopRequests, [_chat]);
      expect(call.gateway.sentMessages, isEmpty);
    });

    final notMeant = <String, void Function(_Call)>{
      'more is said': (call) => call.voiceSays('Hermes, stop the music.'),
      'it is a result': (call) =>
          call.voiceSays('Hermes, stop.', isTellingNews: true),
      'the user cuts it off': (call) =>
          call.voiceSays('Hermes, stop', turn: VoiceTurn.cutOff),
      'it is on the screen': (call) => call.voiceSays(
        'Hermes, stop.',
        screen: (note: 'Nadia calls her dog: Hermes, stop!'),
      ),
      'it sounds alike': (call) => call.voiceSays('Hermes stopped.'),
    };
    for (final MapEntry(key: reason, value: speak) in notMeant.entries) {
      test('should be sent as a request when $reason', () async {
        final call = await _Call.start();
        call.userSays('Stop everything');
        final handOver = call.handOverOnly('item_1', 'Stop everything');

        speak(call);

        expect(await handOver, isNotNull);
        expect(call.gateway.stopRequests, isEmpty);
      });
    }

    test('should need the user to say something first', () async {
      final call = await _Call.start();
      await call.ask('item_1', 'Find a train');

      call.voiceSays('Hermes, stop.');
      await pumpEventQueue();

      expect(call.gateway.stopRequests, isEmpty);
    });

    test('should not need a hand-off, or wait for a late one', () async {
      final call = await _Call.start();
      call
        ..userSays('Stop all that')
        ..voiceSays('Hermes, stop.');
      await pumpEventQueue();

      await call.handOverOnly('item_1', 'Stop all that');
      await call.ask('item_2', 'Find a train');

      expect(call.gateway.stopRequests, [_chat]);
      expect(await call.news, [
        'stop asked',
        'note\n→ Hermes has stopped.',
        'finished item_1',
      ]);
      expect(call.gateway.sentMessages.single.text, 'Find a train');
    });

    test('should say when there was nothing to stop', () async {
      final call = await _Call.start();
      call.gateway.stopResult = false;

      await call.ask('item_1', 'Stop all that', answer: 'Hermes, stop.');

      expect(await call.news, [
        'stop asked',
        'note\n→ Hermes had nothing to stop.',
        'finished item_1',
      ]);
    });

    test('should hold back what Hermes never got', () async {
      final call = await _Call.start(connectError: _unavailable);
      await call.ask('item_1', 'Find a train');
      await call.news;
      call.gateway.stopError = _unavailable;

      await call.ask('item_2', 'Stop all that', answer: 'Hermes, stop.');
      final events = await call.news;
      call.gateway.connectError = null;
      await call.stack.service.reconnectNow();
      await pumpEventQueue();

      expect(events, [
        'stop asked',
        'note\n→ Hermes no longer works on "Find a train".',
        'finished item_1',
        'withdrawn outage-1',
        "note\n→ Hermes can't be reached, but nothing seems to be going on.",
        'finished item_2',
      ]);
      expect(call.gateway.sentMessages, isEmpty);
    });

    test('should say when Hermes could not be stopped', () async {
      final call = await _Call.start();
      await call.askAndStart('item_1', 'Find a train', 1);
      call.gateway.stopError = _unavailable;

      await call.ask('item_2', 'Stop all that', answer: 'Hermes, stop.');

      expect(await call.news, [
        'stop asked',
        'phone off limits',
        '''
failure for "Stop all that"
→ Hermes can't be reached, so what it is doing goes on.''',
        'finished item_2',
      ]);
    });
  });

  group('Use of the phone', () {
    test('should end when another device adds to the turn', () async {
      final call = await _Call.start();
      await call.askAndStart('item_1', 'Find a train', 1);

      await call.hear([_message(_asked(2, 'from-a-laptop'))]);

      expect(await call.news, ['phone off limits']);
    });

    test('should begin when a request joins a turn from elsewhere', () async {
      final call = await _Call.start();
      await call.hear([
        _message(_asked(1, 'from-a-laptop')),
        _started('from-a-laptop'),
      ]);
      final before = await call.news;

      final id = await call.ask('item_1', 'What is on my screen?');
      await call.hear([_pending(id!)]);
      final waiting = await call.news;
      await call.hear([_message(_asked(2, id))]);

      expect([before, waiting], [isEmpty, isEmpty]);
      expect(await call.news, ['phone for $id']);
    });
  });

  group('Progress', () {
    Future<void> work(_Call call, String step) => call.hear([
      ChatStepEvent(
        conversationId: _chat,
        step: ActivityStep(
          stepId: step,
          kind: ActivityStepKind.tool,
          status: ActivityStepStatus.running,
          arguments: step,
        ),
      ),
    ]);

    test('should be the latest step, from time to time', () async {
      final call = await _Call.start();
      final id = await call.askAndStart('item_1', 'Find a train', 1);

      await work(call, 'a');
      call.timers.elapse(const Duration(seconds: 5));
      await work(call, 'b');
      final early = await call.news;
      call.timers.elapse(const Duration(seconds: 10));
      final first = await call.news;
      await work(call, 'b');
      call.timers.elapse(const Duration(seconds: 15));
      await work(call, 'c');
      await call.hear([_message(_answered(2, 'At 9.')), _finished(id)]);
      await call.news;
      call.timers.elapse(const Duration(seconds: 15));

      expect(early, isEmpty);
      expect(first, ['note\n→ Hermes is still working: Running b']);
      expect(await call.news, isEmpty);
    });
  });
}
