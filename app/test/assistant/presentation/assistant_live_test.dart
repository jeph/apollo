import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/assistant/domain/last_assistant_view.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_live.dart';
import 'package:apollo/assistant/presentation/live_notice.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/live/data/hermes_live_chat.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/live/domain/live_session.dart';
import 'package:apollo/live/domain/live_settings.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/screen_share.dart';
import 'package:apollo/live/domain/screen_sharing.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:apollo/notifications/domain/notice.dart';
import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../live/domain/fake_live_microphone.dart';
import '../../live/domain/fake_screen_reader.dart';
import '../../live/domain/fake_screen_share.dart';
import '../../live/domain/fake_telling_judge.dart';
import '../../live/domain/fake_timers.dart';
import '../../live/domain/fake_voice_call.dart';
import '../../support/appearance_fakes.dart';
import '../../support/assistant_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/live_fakes.dart';
import '../../support/phone_control_fakes.dart';

const _table = RequestHandedOver(id: 'table', text: 'Find a table for two.');

void main() {
  late TestChatStack stack;
  late FakeAssistantPlatform platform;
  late FakeLiveMicrophone microphone;
  late FakeVoiceCall voice;
  late FakeTimers timers;
  late FakeScreenShare screen;
  late FakePhoneControl phone;
  late Future<LiveChat> Function(String? conversationId) openChat;
  late MemoryLiveIntroductionRepository introduction;
  late LiveSettings settings;
  late AssistantController assistant;
  late DateTime now;
  late int lastMessageId;

  setUp(() async {
    stack = await TestChatStack.open();
    platform = FakeAssistantPlatform();
    microphone = FakeLiveMicrophone();
    voice = FakeVoiceCall();
    timers = FakeTimers();
    screen = FakeScreenShare();
    introduction = MemoryLiveIntroductionRepository(isAccepted: true);
    now = DateTime(2026, 12, 24, 9);
    lastMessageId = 0;
    phone = FakePhoneControl(enabled: true);
    openChat = (conversationId) => HermesLiveChat.open(
      service: stack.service,
      idGenerator: stack.idGenerator,
      conversationId: conversationId,
      startTimer: timers.start,
      describeStep: (step) => step.toolName ?? '',
    );
    settings = await LiveSettings.load(MemoryLivePreferencesRepository());
    assistant = AssistantController(
      createChat: stack.controller.createView,
      platform: platform,
      preferences: MemoryAssistantPreferencesRepository(),
      isPaired: () => true,
      shelf: await ChatShelf.load(MemoryChatShelfRepository()),
      lastView: await LastAssistantView.load(MemoryAssistantViewRepository()),
      appearance: AppearanceController(
        repository: MemoryAppearanceRepository(),
      ),
      phoneControl: phone,
      phoneControlPreferences: MemoryPhoneControlPreferencesRepository(
        enabled: true,
      ),
      live: AssistantLive(
        platform: platform,
        microphone: microphone,
        openChat: (conversationId) => openChat(conversationId),
        createVoice: (_) => voice,
        judge: FakeTellingJudge(),
        service: stack.service,
        introduction: introduction,
        settings: settings,
        screen: (share: screen, reader: FakeScreenReader()),
        startTimer: timers.start,
        now: () => now,
        agentName: () => 'Jarvis',
      ),
    );
    await assistant.initialize();
    stack.gatewayClient.canStartLive = true;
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

  void microphoneIs({required bool allowed}) {
    final (:selected, :screenAccess, microphone: _, :open) =
        platform.currentState;
    platform.currentState = (
      selected: selected,
      screenAccess: screenAccess,
      microphone: allowed,
      open: open,
    );
  }

  BubbleLook? bubble() => platform.renders.last.live;

  group('Sharing the screen', () {
    ScreenSharing? sharing() => platform.renders.last.sharing;

    test('should start and stop from the bubble', () async {
      await talk();
      final before = sharing();
      await android(const BubbleTouched(BubbleGesture.shareScreen));
      screen.emit(const ScreenShareStarted());
      final whileSharing = sharing();
      await android(const BubbleTouched(BubbleGesture.stopSharing));

      expect(before, const NotSharing());
      expect(whileSharing, const Sharing());
      expect(sharing(), const NotSharing());
      expect((screen.isShared, assistant.isLive), (false, true));
    });

    test('should say so when Android has no way to ask', () async {
      await talk();
      await android(const BubbleTouched(BubbleGesture.shareScreen));
      screen.emit(const ScreenShareRefused(ScreenShareRefusal.unavailable));

      expect(sharing(), const NotSharing(problem: SharingProblem.unavailable));
      expect(assistant.isLive, isTrue);
    });
  });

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

    test('should be able to start again after an unexpected error', () async {
      final openChatAsUsual = openChat;
      openChat = (_) => throw StateError('unexpected');
      final errors = <Object>[];
      await runZonedGuarded(() async {
        await assistant.startLive();
        await pumpEventQueue();
      }, (error, _) => errors.add(error));
      openChat = openChatAsUsual;

      await talk();

      expect(errors, [isStateError]);
      expect(bubble()?.look, LiveLook.listening);
    });

    test('should say so when a voice message has the microphone', () async {
      microphone.answer = const LiveMicrophoneRefused(
        LiveMicrophoneRefusal.inUse,
      );

      await tapLive();

      expect(assistant.liveNotice?.text, 'Finish your voice message first');
      expect((assistant.isLive, voice.isStarted), (false, false));
      expect(platform.sheetOpenings, 0);
    });

    test('should keep the connection while the app is hidden', () async {
      await talk();

      expect(assistant.needsConnection, isTrue);
    });
  });

  group('What a call needs first', () {
    test(
      'should explain Live once, before asking for the microphone',
      () async {
        introduction.isAccepted = false;
        microphoneIs(allowed: false);

        await tapLive();
        final beforeStart = (
          assistant.isIntroducingLive,
          platform.microphoneRequests,
          microphone.holds,
        );
        microphoneIs(allowed: true);
        await assistant.acceptLiveIntroduction();
        await pumpEventQueue();

        expect(beforeStart, (true, 0, 0));
        expect((assistant.isIntroducingLive, assistant.isLive), (false, true));
        expect(introduction.isAccepted, isTrue);
      },
    );

    for (final (name, leave) in [
      ('declined', () async => assistant.declineLiveIntroduction()),
      ('closed', () => android(const AssistantClosed())),
    ]) {
      test('should explain Live again after that was $name', () async {
        introduction.isAccepted = false;
        await tapLive();

        await leave();
        final afterwards = assistant.isIntroducingLive;
        await tapLive();

        expect(afterwards, isFalse);
        expect(assistant.isIntroducingLive, isTrue);
        expect(microphone.holds, 0);
      });
    }

    test('should start at once when the microphone gets allowed', () async {
      microphoneIs(allowed: false);
      await open();
      platform.onMicrophoneRequest = () => microphoneIs(allowed: true);

      final started = await assistant.startLive();
      await pumpEventQueue();

      expect(started, isTrue);
      expect((platform.microphoneRequests, microphone.holds), (1, 1));
    });

    for (final (refusal, remedy) in [
      (MicrophonePermission.denied, LiveRemedy.allowMicrophone),
      (MicrophonePermission.blocked, LiveRemedy.openSettings),
    ]) {
      test('should offer ${remedy.name} when it is ${refusal.name}', () async {
        microphoneIs(allowed: false);
        platform.microphoneRefusal = refusal;

        await tapLive();

        expect(assistant.liveNotice?.remedy, remedy);
        expect((assistant.isLive, microphone.holds), (false, 0));
      });
    }

    test('should start no call that has no bubble', () async {
      platform.showsBubble = false;
      microphoneIs(allowed: false);

      await tapLive();

      expect(assistant.liveNotice?.remedy, LiveRemedy.allowBubble);
      expect(assistant.liveNotice?.detail, contains('Jarvis listens'));
      expect(assistant.isLive, isFalse);
      expect(platform.microphoneRequests, 0);
    });

    for (final (outcome, isAllowed) in [
      ('start once the bubble is allowed', true),
      ('keep the reason when the bubble stays off', false),
    ]) {
      test('should $outcome', () async {
        platform.showsBubble = false;
        await tapLive();
        platform.onBubbleRequest = () => platform.showsBubble = isAllowed;

        await assistant.remedyLive(LiveRemedy.allowBubble);
        await pumpEventQueue();

        expect(assistant.isLive, isAllowed);
        expect(assistant.liveNotice == null, isAllowed);
      });
    }

    test('should start no call for a card that was closed meanwhile', () async {
      microphoneIs(allowed: false);
      await open();
      platform.onMicrophoneRequest = () {
        platform.emit(const AssistantClosed());
        microphoneIs(allowed: true);
      };

      final started = await assistant.startLive();

      expect(started, isFalse);
      expect((assistant.isLive, assistant.liveNotice), (false, null));
    });

    test('should ask for nothing without a card', () async {
      microphoneIs(allowed: false);
      final withoutMicrophone = await assistant.startLive();
      introduction.isAccepted = false;
      final withoutIntroduction = await assistant.startLive();

      expect((withoutMicrophone, withoutIntroduction), (false, false));
      expect(platform.microphoneRequests, 0);
      expect(assistant.isIntroducingLive, isFalse);
    });

    test('should need no card once everything is allowed', () async {
      final started = await assistant.startLive();
      await pumpEventQueue();

      expect((started, assistant.isLive), (true, true));
    });
  });

  group('Whether Live works now', () {
    Future<void> connect({required bool canStartLive}) async {
      stack.gatewayClient
        ..canStartLive = canStartLive
        ..emitConnectionState(ChatGatewayConnectionState.disconnected);
      await pumpEventQueue();
      stack.gatewayClient.emitConnectionState(
        ChatGatewayConnectionState.connected,
      );
      await pumpEventQueue();
    }

    Future<Completer<void>> loseConnection() async {
      final connecting = Completer<void>();
      stack.gatewayClient
        ..pendingConnect = connecting
        ..emitConnectionState(ChatGatewayConnectionState.disconnected);
      await pumpEventQueue();
      return connecting;
    }

    test('should say that Hermes is too old before anything else', () async {
      introduction.isAccepted = false;
      await connect(canStartLive: false);

      await tapLive();

      expect(assistant.offersScreenSharing, isFalse);
      expect(assistant.liveNotice?.title, 'Live needs a newer Hermes');
      expect(assistant.isIntroducingLive, isFalse);
    });

    test('should be blocked until the allowance is back', () async {
      await tapLive();
      await hear(
        CallEnded(UsedUp(resetsAt: now.add(const Duration(hours: 5)))),
      );
      final whileUsedUp = assistant.isLiveBlocked;

      now = now.add(const Duration(hours: 5));

      expect((whileUsedUp, assistant.isLiveBlocked), (true, false));
    });

    test('should wait for a connection that is still coming', () async {
      final connecting = await loseConnection();
      await tapLive();
      final whileConnecting = (assistant.isLiveStarting, microphone.holds);

      connecting.complete();
      await pumpEventQueue();

      expect(whileConnecting, (true, 0));
      expect(microphone.holds, 1);
    });

    test('should give up on it when the card is closed meanwhile', () async {
      final connecting = await loseConnection();
      await tapLive();

      await android(const AssistantClosed());
      final afterwards = (assistant.isLive, bubble());
      connecting.complete();
      await pumpEventQueue();

      expect(afterwards, (false, null));
      expect((assistant.isLive, microphone.holds), (false, 0));
      expect((platform.sheetOpenings, assistant.liveNotice), (0, null));
    });

    test('should go on without the card once the call is starting', () async {
      await tapLive();

      await android(const AssistantClosed());
      await hear(const CallReady());

      expect(assistant.isLive, isTrue);
      expect(bubble()?.look, LiveLook.listening);
    });

    test('should say that Hermes no longer knows the phone', () async {
      stack.gatewayClient.connectError = const ChatUnauthorizedException(
        'Unknown device',
      );
      final connecting = await loseConnection();
      connecting.complete();
      await pumpEventQueue();

      await tapLive();

      expect(assistant.liveNotice?.title, 'This phone is no longer paired');
    });

    test('should give up on a connection that takes too long', () async {
      await loseConnection();
      await tapLive();

      timers.elapse(longestConnecting);
      await pumpEventQueue();

      expect(assistant.liveNotice?.remedy, LiveRemedy.retry);
      expect((assistant.isLive, microphone.holds), (false, 0));
    });

    test('should stop waiting for it when the user gives up', () async {
      await loseConnection();
      await tapLive();

      assistant.hangUpLive();
      await pumpEventQueue();

      expect((assistant.isLive, assistant.liveNotice), (false, null));
    });
  });

  group('With Open in Live', () {
    setUp(
      () => settings.save((
        opensInLive: true,
        voice: null,
        hangsUpWhenQuiet: true,
      )),
    );

    test('should listen at once when the power button is held', () async {
      await open();
      final held = microphone.holds;
      await hear(const CallReady());

      expect(held, 1);
      expect(platform.closes, 1);
      expect(bubble()?.look, LiveLook.listening);
    });

    test('should show text when the bubble brings a chat back', () async {
      await open(resume: true);

      expect(microphone.holds, 0);
      expect(assistant.isLive, isFalse);
    });

    test('should end the call that the power button interrupts', () async {
      await open();
      await hear(const CallReady());
      await android(const AssistantClosed());

      await open();

      expect(assistant.isLive, isFalse);
      expect(microphone.holds, 1);
    });

    test('should stay in text with the reason when no call starts', () async {
      await open();

      await hear(const CallEnded(UsedUp()));

      expect(assistant.liveNotice?.title, contains('used up'));
      expect(assistant.isOpen, isTrue);
      expect(microphone.holds, 1);
    });

    test('should leave no bubble when no call starts', () async {
      await open(resume: true);
      unawaited(assistant.submit('Which stop?'));
      await pumpEventQueue();
      final id = await startTurn();
      await hermes(
        ChatTurnEvent(
          conversationId: id,
          status: ChatTurnStatus.finished,
          timestamp: stack.clock.now(),
        ),
      );
      await android(const AssistantClosed());
      assistant.layout(coversNavigationBar: true, seat: null);
      final before = platform.renders.last.keepsBubble;

      await open();
      await hear(const CallEnded(UsedUp()));
      await android(const AssistantClosed());

      expect(before, isTrue);
      expect(platform.renders.last.keepsBubble, isFalse);
    });

    test('should keep the bubble after a call that Hermes was asked '
        'in', () async {
      await open();
      await hear(const CallReady());
      await android(const AssistantClosed());
      await askForTable();
      await android(const BubbleTouched(BubbleGesture.drop));

      expect(bubble(), isNull);
      expect(platform.renders.last.title, isNotNull);
      expect(platform.renders.last.keepsBubble, isTrue);
    });

    test('should talk in Apollo as well', () async {
      final requests = <AssistantAppRequest>[];
      assistant.appRequests.listen(requests.add);

      await android(const AssistantRequestedInApp());

      expect(microphone.holds, 1);
      expect(requests, isEmpty);
    });

    test('should show its bubble although the card was never open', () async {
      expect(platform.renders, isEmpty);

      await android(const AssistantRequestedInApp());
      await hear(const CallReady());

      expect(bubble()?.look, LiveLook.listening);
      await android(const BubbleTouched(BubbleGesture.drop));
      expect(bubble(), isNull);
    });

    test('should let Hermes see the screen in a call from Apollo', () async {
      await android(const AssistantRequestedInApp());
      await hear(const CallReady());
      await say(_table);

      expect(stack.gatewayClient.sentMessages.last.canShowScreen, isTrue);
    });

    for (final (missing, forbid) in [
      ('the introduction', () => introduction.isAccepted = false),
      ('its bubble', () => platform.showsBubble = false),
    ]) {
      test('should ask about $missing in Apollo, over a new chat', () async {
        final requests = <AssistantAppRequest>[];
        assistant.appRequests.listen(requests.add);
        forbid();

        await android(const AssistantRequestedInApp());
        final asked = (assistant.asksInApp, assistant.isLive);
        await android(const AssistantRequestedInApp());

        expect(asked, (true, false));
        expect(requests, [(conversationId: null, notice: null)]);
        assistant.dismissLiveQuestion();
        expect(
          (assistant.asksInApp, assistant.isIntroducingLive),
          (false, false),
        );
      });
    }

    test('should start in Apollo once the bubble is allowed', () async {
      platform.showsBubble = false;
      await android(const AssistantRequestedInApp());
      platform.onBubbleRequest = () => platform.showsBubble = true;

      await assistant.remedyLive(LiveRemedy.allowBubble);
      await pumpEventQueue();

      expect((assistant.asksInApp, assistant.isLive), (false, true));
    });

    test('should go on with a call while Apollo starts a new chat', () async {
      await open();
      await hear(const CallReady());
      await android(const AssistantClosed());
      final requests = <AssistantAppRequest>[];
      assistant.appRequests.listen(requests.add);

      await android(const AssistantRequestedInApp());

      expect(assistant.isLive, isTrue);
      expect(requests, [(conversationId: null, notice: null)]);
    });
  });

  group('A quiet call', () {
    for (final (hangsUp, isLive) in [(true, false), (false, true)]) {
      test('should ${hangsUp ? '' : 'not '}hang up by itself when that is '
          '${hangsUp ? 'on' : 'off'}', () async {
        await settings.save((
          opensInLive: false,
          voice: null,
          hangsUpWhenQuiet: hangsUp,
        ));
        await talk();

        timers.elapse(longestQuiet);
        await pumpEventQueue();

        expect(assistant.isLive, isLive);
        expect(assistant.liveNotice, isNull);
      });
    }

    test('should last as long as Hermes works', () async {
      await talk();
      await askForTable();

      timers.elapse(longestQuiet);
      await pumpEventQueue();

      expect(assistant.isLive, isTrue);
    });
  });

  group('During a call', () {
    test('should mute from the bubble', () async {
      await talk();

      await android(const BubbleTouched(BubbleGesture.toggleMute));

      expect(voice.isMuted, isTrue);
      expect(bubble()?.look, LiveLook.muted);
    });

    test(
      'should start muted when that is chosen while the chat opens',
      () async {
        final openChatAsUsual = openChat;
        final opening = Completer<void>();
        openChat = (conversationId) async {
          await opening.future;
          return await openChatAsUsual(conversationId);
        };
        await tapLive();
        await android(const BubbleTouched(BubbleGesture.toggleMute));
        final whileOpening = bubble()?.look;

        opening.complete();
        await pumpEventQueue();
        await hear(const CallReady());

        expect(whileOpening, LiveLook.muted);
        expect(bubble()?.look, LiveLook.muted);
        expect(voice.isMuted, isTrue);
      },
    );

    test('should move the bubble with the loudness of speech', () async {
      await talk();

      voice
        ..hearMicrophone(0)
        ..hearMicrophone(0)
        ..hearMicrophone(0.8);
      await pumpEventQueue();

      expect(platform.loudness, [0, 1]);
    });

    test('should tell the news of its chat from the start until the end, but '
        'not on hold', () async {
      final telling = <String?>[];
      assistant.addListener(() {
        final id = assistant.tellingConversationId;
        if (telling.isEmpty || telling.last != id) telling.add(id);
      });
      await tapLive();
      final whileStarting = [...telling];
      await hear(const CallReady());
      final chat = await askForTable();

      microphone.emit(
        const LiveMicrophoneInterrupted(LiveInterruption.lasting),
      );
      await pumpEventQueue();
      microphone.emit(const LiveMicrophoneResumed());
      await pumpEventQueue();
      assistant.hangUpLive();
      await pumpEventQueue();

      expect(whileStarting, [null, chat]);
      expect(telling, [null, chat, null, chat, null]);
    });

    test('should alone bring an answer that comes while the call is still '
        'starting', () async {
      final notices = <Notice>[];
      final subscription = stack.service.watchNotices().listen(notices.add);
      addTearDown(subscription.cancel);
      assistant.addListener(
        () => stack.service.setVisibility(
          conversationId: null,
          previews: const {},
          tellingConversationId: assistant.tellingConversationId,
        ),
      );
      await open();
      await assistant.submit('What time is it?');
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
            content: 'Nine thirty.',
            createdAt: stack.clock.now(),
          ),
          eventId: 'reply',
        ),
      );
      await hermes(
        ChatTurnEvent(
          conversationId: chat,
          status: ChatTurnStatus.finished,
          timestamp: stack.clock.now(),
        ),
      );
      final beforeReady = voice.tellings.length;
      await hear(const CallReady());
      timers.elapse(const Duration(seconds: 3));
      await pumpEventQueue();

      expect((beforeReady, voice.tellings.length), (0, 1));
      await hear(
        const VoiceSaid(
          turnId: 'voice',
          text: 'It is nine thirty.',
          turn: VoiceTurn.finished,
        ),
      );
      assistant.hangUpLive();
      await pumpEventQueue();

      expect(stack.gatewayClient.acknowledgedEventIds, ['reply']);
      expect(notices, isEmpty);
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

  group('Hanging up beside the bubble', () {
    test('should end the call but let Hermes finish with the phone', () async {
      await talk();
      final chat = await askForTable();

      await android(const BubbleTouched(BubbleGesture.hangUp));

      expect(bubble(), isNull);
      expect((assistant.isLive, microphone.isHeld), (false, false));
      expect(platform.sheetOpenings, 0);
      expect(assistant.screenConversationId, chat);
      expect(stack.gatewayClient.stopRequests, isEmpty);
    });

    test('should end a call that is still starting', () async {
      await tapLive();
      await android(const AssistantClosed());
      final wasStarting = assistant.isLiveStarting;

      await android(const BubbleTouched(BubbleGesture.hangUp));

      expect(wasStarting, isTrue);
      expect(bubble(), isNull);
      expect((assistant.isLive, microphone.isHeld), (false, false));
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

    test('should leave the phone to Hermes for a typed question', () async {
      await open();
      await assistant.submit('What is on my screen?');
      await pumpEventQueue();
      final chat = await startTurn();
      unawaited(assistant.startLive());
      await pumpEventQueue();
      await hear(const CallReady());
      await android(const AssistantClosed());

      await android(drop);
      await android(const AssistantDismissed());

      expect(assistant.isLive, isFalse);
      expect(assistant.screenConversationId, chat);
      expect(platform.renders.last.mood, AssistantMood.working);
    });
  });

  group('Opening the chat from the bubble', () {
    const openChat = BubbleTouched(BubbleGesture.openChat);

    test('should show the chat of the call and end it', () async {
      await talk();
      final chat = await askForTable();

      await android(openChat);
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

      await android(openChat);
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

      await android(openChat);
      await android(const AssistantRequestedInApp());

      expect(requests, [(conversationId: chat, notice: null)]);
      expect(assistant.isLive, isFalse);
    });
  });

  group('A call that ends by itself', () {
    for (final (end, notice) in [
      (
        const NotSignedIn(),
        'Hermes isn’t signed in to ChatGPT. '
            'Run “hermes auth add openai-codex” on your Hermes computer and '
            'sign in with your ChatGPT account.',
      ),
      (
        UsedUp(resetsAt: DateTime(2026, 12, 24, 14, 5)),
        'Your ChatGPT voice is used up. It’s back at 2:05 PM. '
            'You can keep typing.',
      ),
      (
        UsedUp(resetsAt: DateTime(2026, 12, 26, 8)),
        'Your ChatGPT voice is used up. '
            'It’s back on Saturday Dec 26 at 8:00 AM. You can keep typing.',
      ),
      (const UsedUp(), 'Your ChatGPT voice is used up. You can keep typing.'),
      (
        const CallRefused(providerMessage: 'Not in your country.'),
        'OpenAI didn’t start Live. Not in your country.',
      ),
      (const CallRefused(), 'OpenAI didn’t start Live'),
      (
        const ConnectionLost(),
        'Live lost its connection to OpenAI. Check the phone’s internet.',
      ),
      (
        const CallUnavailable(),
        'Live couldn’t start. Check the phone’s internet.',
      ),
      (const TimeLimitReached(), 'This call got as long as OpenAI allows'),
    ]) {
      test('should say in the card: $notice', () async {
        await talk();

        await hear(CallEnded(end));
        await open(resume: true);

        expect(platform.sheetOpenings, 1);
        expect(assistant.liveNotice?.text, notice);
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

      expect(assistant.liveNotice?.title, 'Live needs a connection to Hermes');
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
        assistant.liveNotice?.text,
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
      expect(notice?.title, 'Live lost its connection to OpenAI');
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
    test('should end it and show its chat with the power button', () async {
      await talk();
      await askForTable();
      final chat = assistant.liveConversationId;

      await open();

      expect((assistant.isLive, voice.hangUps), (false, 1));
      expect(chat, isNotNull);
      expect(assistant.chat.activeConversationId, chat);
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
