import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/assistant/domain/speech.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_live.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/live/data/hermes_live_chat.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/live/domain/live_session.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../live/domain/fake_live_microphone.dart';
import '../../live/domain/fake_timers.dart';
import '../../live/domain/fake_voice_call.dart';
import '../../support/assistant_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/phone_control_fakes.dart';
import '../../support/speech_fakes.dart';

const _table = RequestHandedOver(id: 'table', text: 'Find a table for two.');

void main() {
  late TestChatStack stack;
  late FakeAssistantPlatform platform;
  late FakeSpeechInput input;
  late FakeSpeechOutput output;
  late FakeLiveMicrophone microphone;
  late FakeVoiceCall voice;
  late FakeTimers timers;
  late FakeVoiceRecorder recorder;
  late FakePhoneControl phone;
  late Future<LiveChat> Function(String? conversationId) openChat;
  late AssistantController assistant;
  late int lastMessageId;

  setUp(() async {
    stack = await TestChatStack.open();
    platform = FakeAssistantPlatform();
    input = FakeSpeechInput();
    output = FakeSpeechOutput();
    microphone = FakeLiveMicrophone();
    voice = FakeVoiceCall();
    timers = FakeTimers();
    lastMessageId = 0;
    recorder = FakeVoiceRecorder();
    phone = FakePhoneControl(enabled: true);
    openChat = (conversationId) => HermesLiveChat.open(
      service: stack.service,
      idGenerator: stack.idGenerator,
      conversationId: conversationId,
      startTimer: timers.start,
      describeStep: (step) => step.toolName ?? '',
    );
    assistant = AssistantController(
      createChat: stack.controller.createView,
      platform: platform,
      input: input,
      output: output,
      recorder: recorder,
      preferences: MemoryAssistantPreferencesRepository(handsFree),
      isPaired: () => true,
      shelf: await ChatShelf.load(MemoryChatShelfRepository()),
      phoneControl: phone,
      phoneControlPreferences: MemoryPhoneControlPreferencesRepository(
        enabled: true,
      ),
      live: AssistantLive(
        platform: platform,
        microphone: microphone,
        openChat: (conversationId) => openChat(conversationId),
        createVoice: (_) => voice,
        isConnected: () => stack.service.connectionSnapshot.isConnected,
        startTimer: timers.start,
        now: () => DateTime(2026, 12, 24, 9),
      ),
    )..layout(dark: false, coversNavigationBar: true, seat: null);
    await assistant.initialize();
    await stack.service.connect(
      ChatGatewayTarget(
        relayUri: Uri.parse('wss://relay.test'),
        mailboxId: 'mailbox',
        deviceId: 'phone',
        deviceSecret: Uint8List(32),
        pluginPublicKey: Uint8List(32),
      ),
    );
    await pumpEventQueue();
  });
  tearDown(() async {
    assistant.dispose();
    await pumpEventQueue();
    await stack.dispose();
  });

  Future<void> android(AssistantEvent event) async {
    platform.emit(event);
    await pumpEventQueue();
  }

  Future<void> open({bool resume = false, String? chat}) =>
      android(AssistantOpened(resume: resume, conversationId: chat));

  Future<void> hear(VoiceEvent event) async {
    voice.emit(event);
    await pumpEventQueue();
  }

  Future<void> hermes(ChatGatewayEvent event) async {
    stack.gatewayClient.emitEvent(event);
    await pumpEventQueue();
  }

  Future<void> tapLive() async {
    await open();
    unawaited(assistant.startLive());
    await pumpEventQueue();
  }

  /// The card closes once the voice is ready.
  Future<void> talk() async {
    await tapLive();
    await hear(const CallReady());
    await android(const AssistantClosed());
  }

  /// Hermes takes what was sent last, into the turn if there is one.
  Future<RecordedChatSend> record() async {
    final sent = stack.gatewayClient.sentMessages.last;
    await hermes(
      ChatIncomingMessageEvent(
        IncomingChatMessage(
          conversationId: sent.conversationId,
          serverMessageId: ++lastMessageId,
          clientMessageId: sent.clientMessageId,
          role: ChatMessageRole.user,
          content: sent.text,
          createdAt: stack.clock.now(),
        ),
      ),
    );
    return sent;
  }

  Future<String> startTurn() async {
    final sent = await record();
    await hermes(
      ChatTurnEvent(
        conversationId: sent.conversationId,
        status: ChatTurnStatus.started,
        clientMessageId: sent.clientMessageId,
        timestamp: stack.clock.now(),
      ),
    );
    return sent.conversationId;
  }

  Future<void> say(RequestHandedOver request) async {
    await hear(request);
    timers.elapse(const Duration(seconds: 3));
    await pumpEventQueue();
  }

  Future<String> askForTable() async {
    await say(_table);
    return await startTurn();
  }

  Future<void> sayStop() async {
    await hear(
      const UserSaid(turnId: 'user', text: 'Stop all that.', isFinal: true),
    );
    await hear(
      const VoiceSaid(
        turnId: 'voice',
        text: 'Hermes, stop.',
        turn: VoiceTurn.finished,
      ),
    );
  }

  BubbleLook? bubble() => platform.renders.last.live;

  group('Starting a call', () {
    test('should keep the card until the voice is ready', () async {
      await tapLive();
      final beforeReady = (platform.closes, bubble());

      await hear(const CallReady());

      expect(beforeReady, (
        0,
        (look: LiveLook.resting, isHermesWorking: false),
      ));
      expect(platform.closes, 1);
      expect(bubble(), (look: LiveLook.listening, isHermesWorking: false));
    });

    test('should start one call however often it is asked for', () async {
      await tapLive();

      await assistant.startLive();

      expect(microphone.holds, 1);
    });

    test('should end the dictation', () async {
      await open();
      unawaited(assistant.talk());
      await pumpEventQueue();
      final listened = input.isListening;

      unawaited(assistant.startLive());
      await pumpEventQueue();
      unawaited(assistant.talk());
      await pumpEventQueue();

      expect(listened, isTrue);
      expect(input.isListening, isFalse);
      expect(assistant.isDictating, isFalse);
    });

    test('should not read a reply aloud meanwhile', () async {
      await open();
      unawaited(assistant.talk());
      await pumpEventQueue();
      input.emit(const Heard('What time is it?'));
      await pumpEventQueue();
      final chat = await startTurn();
      unawaited(assistant.startLive());
      await pumpEventQueue();

      await hermes(
        ChatIncomingMessageEvent(
          IncomingChatMessage(
            conversationId: chat,
            serverMessageId: ++lastMessageId,
            role: ChatMessageRole.assistant,
            content: 'Nine.',
            createdAt: stack.clock.now(),
          ),
        ),
      );
      await hermes(
        ChatTurnEvent(
          conversationId: chat,
          status: ChatTurnStatus.finished,
          timestamp: stack.clock.now(),
        ),
      );

      expect(assistant.chat.isActiveConversationWorking, isFalse);
      expect(output.texts, isEmpty);
    });

    test('should leave a voice message alone that is being recorded', () async {
      input.currentStatus = (
        recognition: SpeechRecognition.unsupported,
        language: 'English (United States)',
      );
      await open();
      await assistant.talk();

      await assistant.startLive();

      expect((assistant.isRecording, recorder.discarded), (true, 0));
      expect((assistant.isLive, microphone.holds), (false, 0));
    });

    test('should be able to start again after an unexpected error', () async {
      final openChatAsUsual = openChat;
      openChat = (_) => throw StateError('unexpected');
      await expectLater(assistant.startLive(), throwsStateError);
      openChat = openChatAsUsual;

      await talk();

      expect(bubble()?.look, LiveLook.listening);
    });

    test('should say so when a voice message has the microphone', () async {
      microphone.answer = const LiveMicrophoneRefused(
        LiveMicrophoneRefusal.inUse,
      );

      await tapLive();

      expect(assistant.liveNotice, 'Finish your voice message first');
      expect((assistant.isLive, voice.isStarted), (false, false));
      expect(platform.sheetOpenings, 0);
    });

    test('should keep the connection while the app is hidden', () async {
      await talk();

      expect(assistant.needsConnection, isTrue);
    });
  });

  group('During a call', () {
    test('should mute with a tap on the bubble', () async {
      await talk();

      await android(const BubbleTouched(BubbleGesture.tap));

      expect(voice.isMuted, isTrue);
      expect(bubble()?.look, LiveLook.muted);
    });

    test('should start muted when tapped while the chat opens', () async {
      final openChatAsUsual = openChat;
      final opening = Completer<void>();
      openChat = (conversationId) async {
        await opening.future;
        return await openChatAsUsual(conversationId);
      };
      await tapLive();
      await android(const BubbleTouched(BubbleGesture.tap));
      final whileOpening = bubble()?.look;

      opening.complete();
      await pumpEventQueue();
      await hear(const CallReady());

      expect(whileOpening, LiveLook.muted);
      expect(bubble()?.look, LiveLook.muted);
      expect(voice.isMuted, isTrue);
    });

    test('should move the bubble with the loudness of speech', () async {
      await talk();

      voice
        ..hearMicrophone(0)
        ..hearMicrophone(0)
        ..hearMicrophone(0.8);
      await pumpEventQueue();

      expect(platform.loudness, [0, 1]);
    });

    test('should show an approval and pass on the choice', () async {
      await talk();
      final chat = await askForTable();
      await hermes(
        ChatPromptEvent(
          ChatActivePrompt(
            kind: ChatPromptKind.approval,
            promptId: 'approval:1',
            conversationId: chat,
            timestamp: stack.clock.now(),
            approval: ChatApprovalPrompt(
              command: 'rm old',
              actions: const [
                ChatApprovalAction(
                  label: 'Allow Once',
                  choice: 'once',
                  style: ChatPromptActionStyle.primary,
                ),
              ],
            ),
          ),
        ),
      );
      final shown = platform.renders.last.approval?.prompt.command;

      await android(
        const ApprovalAnswered(promptId: 'approval:0', choice: 'once'),
      );
      final afterOldTap = stack.gatewayClient.promptResponses.length;
      await android(
        const ApprovalAnswered(promptId: 'approval:1', choice: 'once'),
      );

      expect(shown, 'rm old');
      expect(afterOldTap, 0);
      expect(stack.gatewayClient.promptResponses, hasLength(1));
    });

    test('should let Hermes use the phone for what was said', () async {
      await talk();
      final before = assistant.screenConversationId;

      final chat = await askForTable();

      expect(before, isNull);
      expect(assistant.screenConversationId, chat);
    });
  });

  group('Telling Hermes to stop', () {
    test('should take the phone from a typed question at once', () async {
      await open();
      await assistant.submit('What is on my screen?');
      await pumpEventQueue();
      final chat = await startTurn();
      unawaited(assistant.startLive());
      await pumpEventQueue();
      await hear(const CallReady());
      final before = assistant.screenConversationId;

      await sayStop();

      expect(before, chat);
      expect(assistant.chat.isActiveConversationWorking, isTrue);
      expect(assistant.screenConversationId, isNull);
    });

    test('should not give the phone back when the call ends first', () async {
      await talk();
      await askForTable();
      await sayStop();

      await android(const BubbleTouched(BubbleGesture.drop));

      expect(assistant.isLive, isFalse);
      expect(assistant.chat.isActiveConversationWorking, isTrue);
      expect(assistant.screenConversationId, isNull);
    });

    test('should let Hermes use the phone for the next request', () async {
      await talk();
      final chat = await askForTable();
      await sayStop();
      await hermes(
        ChatTurnEvent(
          conversationId: chat,
          status: ChatTurnStatus.stopped,
          timestamp: stack.clock.now(),
        ),
      );

      const words = 'Find a train.';
      await hear(const UserSaid(turnId: 'next', text: words, isFinal: true));
      await say(const RequestHandedOver(id: 'train', text: words));
      await startTurn();

      expect(assistant.screenConversationId, chat);
    });
  });

  group('Dropping the bubble on the X', () {
    const drop = BubbleTouched(BubbleGesture.drop);

    test('should show no call once the microphone is free', () async {
      final callOver = Completer<void>();
      voice.freeMicrophone = () => callOver.future;
      await talk();

      await android(drop);
      final whileHangingUp = bubble();
      callOver.complete();
      await pumpEventQueue();

      expect(whileHangingUp, isNotNull);
      expect(bubble(), isNull);
      expect((assistant.isLive, microphone.isHeld), (false, false));
      expect(platform.sheetOpenings, 0);
    });

    test('should show no call even when hanging up never ends', () async {
      voice.freeMicrophone = () => Completer<void>().future;
      microphone.release = () async => throw Exception('no service');
      await talk();

      await android(drop);
      timers.elapse(longestEndingStep);
      await pumpEventQueue();

      expect(bubble(), isNull);
      expect(assistant.isLive, isFalse);
    });

    test('should take the phone from Hermes, which goes on working', () async {
      await talk();
      await askForTable();

      await android(drop);
      final afterwards = assistant.screenConversationId;
      await android(const AssistantDismissed());

      expect(afterwards, isNotNull);
      expect(assistant.screenConversationId, isNull);
      expect(stack.gatewayClient.stopRequests, isEmpty);
    });
  });

  group('Tapping the bubble twice', () {
    const doubleTap = BubbleTouched(BubbleGesture.doubleTap);

    test('should show the chat of the call and end it', () async {
      await talk();
      final chat = await askForTable();

      await android(doubleTap);
      final whileOpening = bubble();
      await open(resume: true, chat: 'other-chat-with-news');

      expect(platform.sheetOpenings, 1);
      expect(whileOpening, isNotNull);
      expect(bubble(), isNull);
      expect(assistant.chat.activeConversationId, chat);
      expect(assistant.mood, AssistantMood.working);
      expect(assistant.screenConversationId, chat);
      expect(voice.hangUps, 1);
    });

    test('should end the call even if Android shows no card', () async {
      await talk();

      await android(doubleTap);
      timers.elapse(longestSheetOpening);
      await pumpEventQueue();

      expect(bubble(), isNull);
      expect(assistant.isLive, isFalse);
    });

    test('should show the chat in Apollo when that is in front', () async {
      final requests = <AssistantAppRequest>[];
      assistant.appRequests.listen(requests.add);
      await talk();
      final chat = await askForTable();

      await android(doubleTap);
      await android(const AssistantRequestedInApp());

      expect(requests, [(conversationId: chat, notice: null)]);
      expect(assistant.isLive, isFalse);
    });
  });

  group('A call that ends by itself', () {
    for (final (end, notice) in [
      (
        const NotSignedIn(),
        'Hermes isn’t signed in to ChatGPT, which Live needs',
      ),
      (
        UsedUp(resetsAt: DateTime(2026, 12, 24, 14, 5)),
        'Your ChatGPT plan’s voice is used up. It’s back at 2:05 PM',
      ),
      (
        UsedUp(resetsAt: DateTime(2026, 12, 26, 8)),
        'Your ChatGPT plan’s voice is used up. '
            'It’s back on Saturday Dec 26 at 8:00 AM',
      ),
      (const UsedUp(), 'Your ChatGPT plan’s voice is used up'),
      (
        const CallRefused(providerMessage: 'Not in your country.'),
        'OpenAI didn’t start Live: Not in your country.',
      ),
      (const CallRefused(), 'OpenAI didn’t start Live'),
      (const ConnectionLost(), 'Live lost its connection to OpenAI'),
      (
        const CallUnavailable(),
        'Live couldn’t start. Check your internet and try again',
      ),
      (const TimeLimitReached(), 'This Live call got as long as OpenAI allows'),
    ]) {
      test('should say in the card: $notice', () async {
        await talk();

        await hear(CallEnded(end));
        await open(resume: true);

        expect(platform.sheetOpenings, 1);
        expect(assistant.liveNotice, notice);
        expect(bubble(), isNull);
      });
    }

    test('should say when there was no connection to Hermes', () async {
      await tapLive();
      stack.gatewayClient.emitConnectionState(
        ChatGatewayConnectionState.disconnected,
      );
      await pumpEventQueue();

      await hear(const CallEnded(CallUnavailable()));

      expect(assistant.liveNotice, 'Live needs a connection to Hermes');
    });

    test('should say when the phone itself is offline', () async {
      await talk();
      stack.gatewayClient.emitConnectionState(
        ChatGatewayConnectionState.disconnected,
      );
      await pumpEventQueue();

      await hear(const CallEnded(ConnectionLost()));
      await open(resume: true);

      expect(
        assistant.liveNotice,
        'Live ended because the phone lost its connection',
      );
    });

    test('should say it in the card that is still open', () async {
      await tapLive();

      await hear(const CallEnded(NotSignedIn()));

      expect(platform.sheetOpenings, 0);
      expect(assistant.liveNotice, isNotNull);
      expect(assistant.isLive, isFalse);
    });

    test('should wait with the reason while the phone is locked', () async {
      platform.refusesSheet = true;
      await talk();
      await hear(const CallEnded(ConnectionLost()));
      final onceLocked = (bubble(), assistant.isLive);

      await open(resume: true);
      final notice = assistant.liveNotice;
      await android(const AssistantClosed());

      expect(onceLocked, (null, false));
      expect(notice, 'Live lost its connection to OpenAI');
      expect(assistant.liveNotice, isNull);
    });

    test('should open no card when it was hung up or went quiet', () async {
      await talk();

      microphone.emit(const LiveHangUpRequested());
      await pumpEventQueue();

      expect(platform.sheetOpenings, 0);
      expect((bubble(), assistant.liveNotice), (null, null));
    });

    test('should leave Hermes to work on with the phone', () async {
      await talk();
      final chat = await askForTable();

      await hear(const CallEnded(WentQuiet()));

      expect(platform.renders.last.mood, AssistantMood.working);
      expect(assistant.screenConversationId, chat);
      expect(assistant.needsConnection, isTrue);
    });
  });

  test('should not interrupt Hermes on the phone when the call ends after '
      'something was added', () async {
    await talk();
    final chat = await askForTable();
    await say(const RequestHandedOver(id: 'three', text: 'Make it three.'));
    final added = await record();
    final action = phone.pendingAction = Completer();
    await hermes(
      ChatPhoneActionEvent(
        requestId: 'open',
        conversationId: chat,
        action: const OpenAppAction('Clock'),
      ),
    );

    await hear(const CallEnded(WentQuiet()));
    action.complete(phone.result);
    await pumpEventQueue();

    expect(assistant.isLive, isFalse);
    expect(phone.performed.single.task, added.clientMessageId);
    expect(phone.ends, 0);
    expect(stack.gatewayClient.phoneReports.single.error, isNull);
  });

  group('Something else during a call', () {
    test('should end it for a new chat with the power button', () async {
      await talk();
      await askForTable();

      await open();

      expect((assistant.isLive, voice.hangUps), (false, 1));
      expect(assistant.isNewChat, isTrue);
    });

    test('should go on when Apollo is opened', () async {
      await talk();

      await android(const AssistantRequestedInApp());

      expect(assistant.isLive, isTrue);
    });

    test('should end it when the phone is unpaired', () async {
      await talk();

      assistant.unpair();
      await pumpEventQueue();

      expect((assistant.isLive, voice.hangUps), (false, 1));
    });

    test('should start another call after the first one', () async {
      await talk();
      await android(const BubbleTouched(BubbleGesture.drop));
      voice = FakeVoiceCall();

      await talk();

      expect(assistant.isLive, isTrue);
      expect(bubble()?.look, LiveLook.listening);
    });
  });
}
