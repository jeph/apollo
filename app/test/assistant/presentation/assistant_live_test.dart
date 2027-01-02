import 'dart:async';

import 'package:apollo/android_control/domain/android_control.dart';
import 'package:apollo/assistant/data/desktop_assistant.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_live.dart';
import 'package:apollo/assistant/presentation/live_notice.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/live/data/hermes_live_chat.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/call_kind.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/live/domain/live_session.dart';
import 'package:apollo/live/domain/live_settings.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:apollo/notifications/domain/notice.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../live/domain/fake_headset.dart';
import '../../live/domain/fake_live_microphone.dart';
import '../../live/domain/fake_telling_judge.dart';
import '../../live/domain/fake_timers.dart';
import '../../live/domain/fake_voice_call.dart';
import '../../support/android_control_fakes.dart';
import '../../support/assistant_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/live_fakes.dart';

const _table = RequestHandedOver(id: 'table', text: 'Find a table for two.');

void main() {
  late TestChatStack stack;
  late FakeAssistantPlatform platform;
  late FakeLiveMicrophone microphone;
  late FakeHeadset headset;
  late FakeVoiceCall voice;
  late List<CallKind> kinds;
  late FakeTimers timers;
  late FakeAndroidControl control;
  late Future<LiveChat> Function(CallKind kind, String? conversationId)
  openChat;
  late MemoryLiveIntroductionRepository introduction;
  late LiveSettings settings;
  late AssistantController assistant;
  late DateTime now;
  late int lastMessageId;

  setUp(() async {
    stack = await TestChatStack.open();
    platform = FakeAssistantPlatform();
    microphone = FakeLiveMicrophone();
    headset = FakeHeadset();
    voice = FakeVoiceCall();
    kinds = [];
    timers = FakeTimers();
    introduction = MemoryLiveIntroductionRepository(isAccepted: true);
    now = DateTime(2026, 12, 24, 9);
    lastMessageId = 0;
    control = FakeAndroidControl(enabled: true);
    openChat = (kind, conversationId) => HermesLiveChat.open(
      service: stack.service,
      idGenerator: stack.idGenerator,
      conversationId: conversationId,
      startTimer: timers.start,
      describeStep: (step) => step.toolName ?? '',
      isTranscribed: kind.isTranscribed,
    );
    settings = await LiveSettings.load(MemoryLivePreferencesRepository());
    assistant = await buildTestAssistant(
      stack,
      platform,
      androidControl: control,
      androidControlPreferences: MemoryAndroidControlPreferencesRepository(
        enabled: true,
      ),
      live: AssistantLive(
        platform: platform,
        microphone: microphone,
        headset: headset,
        openChat: (kind, conversationId) => openChat(kind, conversationId),
        createVoice: (kind, _) {
          kinds.add(kind);
          return voice;
        },
        judge: FakeTellingJudge(),
        service: stack.service,
        introduction: introduction,
        settings: settings,
        startTimer: timers.start,
        now: () => now,
        agentName: () => 'Jarvis',
      ),
    );
    addTearDown(() async {
      assistant.dispose();
      await pumpEventQueue();
    });
    await assistant.initialize();
    await stack.service.connect(testGatewayTarget());
    await pumpEventQueue();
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
    final (:selected, :screenAccess, microphone: _) = platform.currentState;
    platform.currentState = (
      selected: selected,
      screenAccess: screenAccess,
      microphone: allowed,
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
        (
          look: LiveLook.resting,
          isMuted: false,
          isOnHold: false,
          isHermesWorking: false,
        ),
      ));
      expect(platform.closes, 1);
      expect(bubble(), (
        look: LiveLook.listening,
        isMuted: false,
        isOnHold: false,
        isHermesWorking: false,
      ));
    });

    test('should start one call however often it is asked for', () async {
      await tapLive();

      await assistant.startLive();

      expect(microphone.holds, 1);
    });

    test('should be able to start again after an unexpected error', () async {
      final openChatAsUsual = openChat;
      openChat = (_, _) => throw StateError('unexpected');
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

  group('Pilot', () {
    Future<void> tapPilot() async {
      await open();
      unawaited(assistant.startLive(kind: CallKind.pilot));
      await pumpEventQueue();
    }

    test('should take the place of a Live call', () async {
      await tapPilot();
      final whileStarting = (assistant.isLiveStarting, assistant.callKind);

      final startsLiveToo = await assistant.startLive();
      await hear(const CallReady());

      expect(whileStarting, (true, CallKind.pilot));
      expect(startsLiveToo, isFalse);
      expect(kinds, [CallKind.pilot]);
      expect(microphone.holds, 1);
      expect(assistant.callKind, CallKind.pilot);
    });

    test('should hear the user whatever else plays', () async {
      await tapPilot();

      expect(microphone.listensThroughout, isTrue);
    });

    test('should not start during a Live call', () async {
      await talk();

      final starts = await assistant.startLive(kind: CallKind.pilot);

      expect(starts, isFalse);
      expect(kinds, [CallKind.live]);
      expect(assistant.callKind, CallKind.live);
    });

    test('should keep the device from Hermes, also for what is '
        'typed', () async {
      await open();
      await assistant.submit('What is on my screen?');
      await pumpEventQueue();
      final typedChat = await startTurn();
      final before = assistant.screenConversationId;
      unawaited(assistant.startLive(kind: CallKind.pilot));
      await pumpEventQueue();
      await hear(const CallReady());
      final whileOn = assistant.screenConversationId;

      await askForTable();
      final spoken = stack.gatewayClient.sentMessages.last;
      await assistant.submit('For five people');
      await pumpEventQueue();
      final typed = stack.gatewayClient.sentMessages.last;

      expect((before, whileOn), (typedChat, null));
      expect(spoken.text, 'Find a table for two.');
      expect((spoken.canShowScreen, spoken.canControlAndroid), (false, false));
      expect(typed.text, 'For five people');
      expect((typed.canShowScreen, typed.canControlAndroid), (false, false));
      expect(assistant.screenConversationId, isNull);
    });

    test('should lead to Mobile control when that is off', () async {
      await tapPilot();
      await hear(const CallEnded(DeviceControlOff()));
      final notice = assistant.liveNotice;

      await assistant.remedyLive(notice!.remedy!);

      expect(
        notice.text,
        'Pilot needs Mobile control. '
        'Turn on Apollo in Android’s accessibility settings.',
      );
      expect((platform.controlSettingsOpenings, platform.closes), (1, 1));
    });

    test('should try Pilot again when the screen was not shared', () async {
      await tapPilot();
      await hear(const CallEnded(ScreenNotShared()));
      final notice = assistant.liveNotice;
      voice = FakeVoiceCall();

      await assistant.remedyLive(notice!.remedy!);
      await pumpEventQueue();

      expect(notice.text, 'Pilot needs to see your screen');
      expect(kinds, [CallKind.pilot, CallKind.pilot]);
    });

    test('should lead to where a Mac lets Apollo see the screen', () async {
      platform.system = macSystem('⇧⌥Space');
      await tapPilot();
      await hear(const CallEnded(ScreenNotShared()));
      final notice = assistant.liveNotice;

      await assistant.remedyLive(notice!.remedy!);

      expect(
        notice.text,
        'Pilot needs to see your screen. Turn on Apollo in System Settings, '
        'under Privacy & Security, Screen & System Audio Recording.',
      );
      expect(platform.screenSettingsOpenings, 1);
    });

    test('should say why it ended when sharing was stopped', () async {
      await tapPilot();

      await hear(const CallEnded(ScreenSharingStopped()));

      expect(
        assistant.liveNotice?.text,
        'Pilot ended because you stopped sharing your screen',
      );
    });

    test('should say why it ended when the display changed', () async {
      await tapPilot();

      await hear(const CallEnded(DisplayChanged()));

      expect(
        assistant.liveNotice?.text,
        'Pilot ended because your display changed',
      );
    });

    test('should say its own name when it could not start', () async {
      await tapPilot();

      await hear(const CallEnded(CallUnavailable()));

      expect(
        assistant.liveNotice?.text,
        'Pilot couldn’t start. Check the device’s internet.',
      );
    });

    test('should leave Live alone when its allowance is used up', () async {
      await tapPilot();

      await hear(
        CallEnded(UsedUp(resetsAt: now.add(const Duration(hours: 5)))),
      );

      expect(
        assistant.liveNotice?.title,
        'Your ChatGPT allowance for Pilot is used up',
      );
      expect(assistant.isLiveBlocked(CallKind.pilot), isTrue);
      expect(assistant.isLiveBlocked(CallKind.live), isFalse);
    });

    test('should go on as long as it uses the device', () async {
      await tapPilot();
      await hear(const CallReady());
      timers.elapse(const Duration(minutes: 1, seconds: 59));

      await hear(const VoiceActed());
      timers.elapse(const Duration(minutes: 1, seconds: 59));
      await pumpEventQueue();
      final afterActing = assistant.isLive;
      timers.elapse(const Duration(seconds: 1));
      await pumpEventQueue();

      expect((afterActing, assistant.isLive), (true, false));
    });

    test('should not come with the headset button', () async {
      await tapPilot();
      await hear(const CallEnded(HungUp()));
      voice = FakeVoiceCall();

      headset.press();
      await pumpEventQueue();

      expect(kinds, [CallKind.pilot, CallKind.live]);
    });
  });

  group('The headset button', () {
    Future<void> press() async {
      headset.press();
      await pumpEventQueue();
    }

    Future<void> release() async {
      headset.release();
      await pumpEventQueue();
    }

    test(
      'should start a call without the card and say when it hears',
      () async {
        await press();
        final beforeReady = headset.sounds.toList();

        await hear(const CallReady());

        expect(beforeReady, isEmpty);
        expect(headset.sounds, ['listening']);
        expect(bubble()?.look, LiveLook.listening);
        expect((platform.sheetOpenings, platform.closes), (0, 0));
      },
    );

    test('should connect while the microphone of the headset opens', () async {
      microphone.answer = const LiveMicrophoneOpening();
      await press();
      await hear(const CallReady());
      final beforeItOpened = (voice.isMuted, headset.sounds.length);

      microphone.emit(const LiveMicrophoneStarted());
      await pumpEventQueue();

      expect(beforeItOpened, (true, 0));
      expect(voice.isMuted, isFalse);
      expect(headset.sounds, ['listening']);
    });

    test('should play a problem when the headset does not open', () async {
      microphone.answer = const LiveMicrophoneOpening();
      await press();
      await hear(const CallReady());

      microphone.emit(
        const LiveMicrophoneRefused(LiveMicrophoneRefusal.unavailable),
      );
      await pumpEventQueue();

      expect((assistant.isLive, voice.hangUps), (false, 1));
      expect(headset.sounds, ['problem']);
    });

    test('should say only once per call that it hears', () async {
      await press();
      await hear(const CallReady());
      await hear(const VoiceStartedSpeaking());
      await hear(const VoiceStoppedSpeaking());

      expect(headset.sounds, ['listening']);
    });

    test('should hang up when pressed again', () async {
      await press();
      await hear(const CallReady());

      await release();

      expect((assistant.isLive, microphone.isHeld), (false, false));
      expect(voice.hangUps, 1);
      expect(headset.sounds, ['listening', 'ended']);
    });

    test('should start no call when pressed again at once', () async {
      headset
        ..press()
        ..release();
      await pumpEventQueue();

      expect((assistant.isLive, voice.isStarted), (false, false));
    });

    test('should start a new chat, whatever chat was open', () async {
      final opened = <String?>[];
      final openAsUsual = openChat;
      openChat = (kind, id) {
        opened.add(id);
        return openAsUsual(kind, id);
      };
      await talk();
      await askForTable();
      assistant.hangUpLive();
      await pumpEventQueue();
      final openBefore = assistant.chat.activeConversationId;
      opened.clear();
      voice = FakeVoiceCall();

      await press();

      expect(openBefore, isNotNull);
      expect(opened, [null]);
    });

    test('should start again after a call', () async {
      await press();
      await release();
      voice = FakeVoiceCall();

      await press();
      await hear(const CallReady());

      expect(assistant.isLive, isTrue);
      expect(headset.sounds, ['ended', 'listening']);
    });

    test('should reconnect when Apollo was long in the background', () async {
      stack.service.setForeground(active: false, suspendConnection: true);
      stack.delayScheduler.fireNext();
      await pumpEventQueue();
      final before = stack.service.isConnected;

      await press();
      await hear(const CallReady());

      expect((before, stack.service.isConnected), (false, true));
      expect(headset.sounds, ['listening']);
    });

    test('should wait for a connection that is still on its way', () async {
      final disconnecting = Completer<void>();
      stack.gatewayClient.disconnectGate = disconnecting;
      stack.service.setForeground(active: false, suspendConnection: true);
      stack.delayScheduler.fireNext();
      await pumpEventQueue();

      await press();
      final whileDisconnecting = (voice.isStarted, headset.sounds.toList());
      disconnecting.complete();
      stack.gatewayClient.disconnectGate = null;
      await pumpEventQueue();
      await hear(const CallReady());

      expect(whileDisconnecting.$1, isFalse);
      expect(whileDisconnecting.$2, isEmpty);
      expect(headset.sounds, ['listening']);
    });

    test('should hang up without a word after the chosen quiet time', () async {
      await settings.save((
        opensInLive: false,
        voice: null,
        quietTime: const Duration(minutes: 5),
      ));
      await press();
      await hear(const CallReady());

      timers.elapse(const Duration(minutes: 4, seconds: 59));
      await pumpEventQueue();
      final before = assistant.isLive;
      timers.elapse(const Duration(seconds: 1));
      await pumpEventQueue();

      expect((before, assistant.isLive), (true, false));
      expect(headset.sounds, ['listening', 'ended']);
      expect(platform.messages, isEmpty);
    });

    test('should play a problem and keep the reason for the card', () async {
      microphone.answer = const LiveMicrophoneRefused(
        LiveMicrophoneRefusal.call,
      );

      await press();

      expect(headset.sounds, ['problem']);
      expect(platform.sheetOpenings, 0);
      expect(
        assistant.liveNotice?.title,
        'Live can’t start during a phone call',
      );
    });

    test('should play a problem when the call is lost', () async {
      await press();
      await hear(const CallReady());

      await hear(const CallEnded(ConnectionLost()));

      expect(headset.sounds, ['listening', 'problem']);
      expect((assistant.isLive, platform.sheetOpenings), (false, 0));
    });

    for (final (name, breakSetup) in [
      ('Live was never explained', () => introduction.isAccepted = false),
      ('the microphone is not allowed', () => microphoneIs(allowed: false)),
      ('the bubble is not allowed', () => platform.showsBubble = false),
    ]) {
      test('should play a problem and ask nothing when $name', () async {
        breakSetup();

        await press();

        expect(headset.sounds, ['problem']);
        expect(assistant.isIntroducingLive, isFalse);
        expect((platform.microphoneRequests, microphone.holds), (0, 0));
      });
    }

    test('should leave a call alone that the headset did not start', () async {
      await talk();

      await release();

      expect(assistant.isLive, isTrue);
      expect(headset.sounds, isEmpty);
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
    Future<Completer<void>> loseConnection() async {
      final connecting = Completer<void>();
      stack.gatewayClient
        ..pendingConnect = connecting
        ..emitConnectionState(ChatGatewayConnectionState.disconnected);
      await pumpEventQueue();
      return connecting;
    }

    test('should be blocked until the allowance is back', () async {
      await tapLive();
      await hear(
        CallEnded(UsedUp(resetsAt: now.add(const Duration(hours: 5)))),
      );
      final whileUsedUp = assistant.isLiveBlocked(CallKind.live);

      now = now.add(const Duration(hours: 5));

      expect(
        (whileUsedUp, assistant.isLiveBlocked(CallKind.live)),
        (true, false),
      );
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

    test('should say that Hermes no longer knows the device', () async {
      stack.gatewayClient.connectError = const ChatUnauthorizedException(
        'Unknown device',
      );
      final connecting = await loseConnection();
      connecting.complete();
      await pumpEventQueue();

      await tapLive();

      expect(assistant.liveNotice?.title, 'This device is no longer paired');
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
        quietTime: const Duration(minutes: 2),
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

      await hear(CallEnded(UsedUp(resetsAt: now)));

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
        ChatTurnEvent(conversationId: id, status: ChatTurnStatus.finished),
      );
      await android(const AssistantClosed());
      assistant.layout(reachesBottomEdge: true, seat: null);
      final before = platform.renders.last.keepsBubble;

      await open();
      await hear(CallEnded(UsedUp(resetsAt: now)));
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
        expect(requests, [
          (conversationId: null, newConversationId: null, notice: null),
        ]);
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
      expect(requests, [
        (conversationId: null, newConversationId: null, notice: null),
      ]);
    });
  });

  group('A quiet call', () {
    test('should hang up by itself after the chosen time', () async {
      await settings.save((
        opensInLive: false,
        voice: null,
        quietTime: const Duration(minutes: 5),
      ));
      await talk();

      timers.elapse(const Duration(minutes: 4, seconds: 59));
      await pumpEventQueue();
      final before = assistant.isLive;
      timers.elapse(const Duration(seconds: 1));
      await pumpEventQueue();

      expect((before, assistant.isLive), (true, false));
      expect(platform.messages, ['Live hung up after 5 quiet minutes']);
      expect(assistant.liveNotice, isNull);
    });

    test('should not hang up by itself when that is off', () async {
      await settings.save((opensInLive: false, voice: null, quietTime: null));
      await talk();

      timers.elapse(const Duration(hours: 1));
      await pumpEventQueue();

      expect(assistant.isLive, isTrue);
    });

    test('should last as long as Hermes works', () async {
      await talk();
      await askForTable();

      timers.elapse(const Duration(minutes: 2));
      await pumpEventQueue();

      expect(assistant.isLive, isTrue);
    });
  });

  group('During a call', () {
    test('should mute from the bubble', () async {
      await talk();

      await android(const BubbleTouched(BubbleGesture.toggleMute));

      expect(voice.isMuted, isTrue);
      expect(bubble()?.isMuted, isTrue);
    });

    test(
      'should start muted when that is chosen while the chat opens',
      () async {
        final openChatAsUsual = openChat;
        final opening = Completer<void>();
        openChat = (kind, conversationId) async {
          await opening.future;
          return await openChatAsUsual(kind, conversationId);
        };
        await tapLive();
        await android(const BubbleTouched(BubbleGesture.toggleMute));
        final whileOpening = bubble()?.isMuted;

        opening.complete();
        await pumpEventQueue();
        await hear(const CallReady());

        expect(whileOpening, isTrue);
        expect(bubble()?.isMuted, isTrue);
        expect(voice.isMuted, isTrue);
      },
    );

    test('should move the bubble with the loudness of speech', () async {
      await talk();

      voice
        ..hearMicrophone(0.8)
        ..hearMicrophone(0.8)
        ..hearMicrophone(0);
      await pumpEventQueue();

      expect(platform.loudness, [(user: 1, voice: 0), (user: 0, voice: 0)]);
    });

    test('should show the user also while the voice talks', () async {
      await talk();
      await hear(const VoiceStartedSpeaking());

      voice
        ..hearMicrophone(0.8)
        ..hearVoice(0.8)
        ..hearVoice(0);
      await pumpEventQueue();

      expect(platform.loudness, [
        (user: 1, voice: 0),
        (user: 1, voice: 1),
        (user: 1, voice: 0),
      ]);
    });

    test('should move less for the softer words of the voice', () async {
      await talk();
      await hear(const VoiceStartedSpeaking());

      voice
        ..hearVoice(0.4)
        ..hearVoice(0.1);
      await pumpEventQueue();

      expect(platform.loudness, [(user: 0, voice: 1), (user: 0, voice: 0.25)]);
    });

    test('should move with the voice until its last word is heard', () async {
      await talk();
      await hear(const VoiceStartedSpeaking());
      voice.hearVoice(0.8);
      await hear(const VoiceStoppedSpeaking());

      voice
        ..hearVoice(0.4)
        ..hearVoice(0);
      await pumpEventQueue();

      expect(platform.loudness, [
        (user: 0, voice: 1),
        (user: 0, voice: 0.5),
        (user: 0, voice: 0),
      ]);
    });

    test(
      'should be silent once the call ends in the middle of a word',
      () async {
        await talk();
        await hear(const VoiceStartedSpeaking());
        voice
          ..hearMicrophone(0.8)
          ..hearVoice(0.8);

        assistant.hangUpLive();
        await pumpEventQueue();

        expect(platform.loudness.last, (user: 0, voice: 0));
      },
    );

    test('should let the sound of other apps interrupt it', () async {
      await tapLive();

      expect(microphone.listensThroughout, isFalse);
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

      microphone.emit(const LiveMicrophoneInterrupted());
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
          VisibleChats(
            conversationIds: const {},
            previews: const {},
            tellingConversationId: assistant.tellingConversationId,
          ),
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
        ChatTurnEvent(conversationId: chat, status: ChatTurnStatus.finished),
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
            promptId: 'approval:1',
            conversationId: chat,
            timestamp: stack.clock.now(),
            content: ChatApprovalPrompt(
              command: 'rm old',
              actions: const [
                ChatPromptAction(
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

    test('should let Hermes use the device for what was said', () async {
      await talk();
      final before = assistant.screenConversationId;

      final chat = await askForTable();

      expect(before, isNull);
      expect(assistant.screenConversationId, chat);
    });
  });

  group('Telling Hermes to stop', () {
    test('should take the device from a typed question at once', () async {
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

    test('should not give the device back when the call ends first', () async {
      await talk();
      await askForTable();
      await sayStop();

      await android(const BubbleTouched(BubbleGesture.drop));

      expect(assistant.isLive, isFalse);
      expect(assistant.chat.isActiveConversationWorking, isTrue);
      expect(assistant.screenConversationId, isNull);
    });

    test('should let Hermes use the device for the next request', () async {
      await talk();
      final chat = await askForTable();
      await sayStop();
      await hermes(
        ChatTurnEvent(conversationId: chat, status: ChatTurnStatus.stopped),
      );

      const words = 'Find a train.';
      await hear(const UserSaid(turnId: 'next', text: words, isFinal: true));
      await say(const RequestHandedOver(id: 'train', text: words));
      await startTurn();

      expect(assistant.screenConversationId, chat);
    });
  });

  group('Hanging up beside the bubble', () {
    test('should end the call but let Hermes finish with the device', () async {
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

    test('should take the device from Hermes, which goes on working', () async {
      await talk();
      await askForTable();

      await android(drop);
      final afterwards = assistant.screenConversationId;
      await android(const AssistantDismissed());

      expect(afterwards, isNotNull);
      expect(assistant.screenConversationId, isNull);
      expect(stack.gatewayClient.stopRequests, isEmpty);
    });

    test('should leave the device to Hermes for a typed question', () async {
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

  group('Chat during a call', () {
    const toggleChat = BubbleTouched(BubbleGesture.toggleChat);
    const spoken = UserSaid(turnId: 'hi', text: 'Hi there', isFinal: true);

    Future<void> openChat() async {
      await android(toggleChat);
      await open(resume: true, chat: 'other-chat-with-news');
    }

    bool isChatOn() => platform.renders.last.isChatOn;

    test('should be off at the start of every call', () async {
      await talk();
      final atFirst = isChatOn();
      await openChat();
      final whileOn = isChatOn();
      assistant.hangUpLive();
      await pumpEventQueue();
      voice = FakeVoiceCall();

      await talk();

      expect((atFirst, whileOn, isChatOn()), (false, true, false));
    });

    test('should show the chat of the call, which goes on', () async {
      await talk();
      final chat = await askForTable();

      await openChat();

      expect(platform.sheetOpenings, 1);
      expect((assistant.isLive, voice.hangUps), (true, 0));
      expect(assistant.chat.activeConversationId, chat);
      expect(assistant.place, AssistantPlace.chat);
    });

    test('should fold and open again without ending the call', () async {
      await talk();
      await openChat();

      await android(const AssistantClosed());
      await open(resume: true);

      expect((assistant.isLive, isChatOn()), (true, true));
    });

    test('should close the card when it is turned off', () async {
      await talk();
      await openChat();
      final closes = platform.closes;

      assistant.toggleLiveChat();
      await android(const AssistantClosed());

      expect((assistant.isLive, isChatOn()), (true, false));
      expect(platform.closes, closes + 1);
    });

    test('should be open for an approval beside the bubble', () async {
      await talk();
      final chat = await askForTable();

      await android(const BubbleTouched(BubbleGesture.openChat));
      await open(resume: true);

      expect((assistant.isLive, isChatOn()), (true, true));
      expect(assistant.chat.activeConversationId, chat);
    });

    test('should go off when Android shows no card', () async {
      await talk();

      await android(toggleChat);
      timers.elapse(longestSheetOpening);
      await pumpEventQueue();

      expect((assistant.isLive, isChatOn()), (true, false));
    });

    test('should show its chat in Apollo when that is in front', () async {
      final requests = <AssistantAppRequest>[];
      assistant.appRequests.listen(requests.add);
      await talk();
      final chat = await askForTable();

      await android(toggleChat);
      await android(const AssistantRequestedInApp());

      expect(requests, [
        (conversationId: chat, newConversationId: null, notice: null),
      ]);
      expect((assistant.isLive, isChatOn()), (true, false));
    });

    test('should start the chat of the call in Apollo too', () async {
      final requests = <AssistantAppRequest>[];
      assistant.appRequests.listen(requests.add);
      await talk();

      await android(toggleChat);
      await android(const AssistantRequestedInApp());

      expect(requests, [
        (
          conversationId: null,
          newConversationId: assistant.liveConversationId,
          notice: null,
        ),
      ]);
    });

    test('should start the chat of the call with a typed message', () async {
      await talk();
      final chat = assistant.liveConversationId;
      await openChat();

      await assistant.submit('Find a table for two');
      await pumpEventQueue();

      final sent = stack.gatewayClient.sentMessages.single;
      expect((sent.conversationId, sent.fromLive), (chat, true));
      expect(assistant.chat.activeConversationId, chat);
      expect(voice.typedNotes, ['Find a table for two']);
    });

    test('should add to what Hermes is doing', () async {
      await talk();
      await askForTable();
      await openChat();

      await assistant.submit('For five people');
      await pumpEventQueue();

      expect(stack.gatewayClient.stopRequests, isEmpty);
      expect(stack.gatewayClient.sentMessages.last.wasTyped, isTrue);
    });

    test('should keep what is typed when the voice asks first', () async {
      await talk();
      await openChat();
      final page = assistant.chat.page..draft = 'At the win';

      final chat = await askForTable();

      expect(assistant.chat.activeConversationId, chat);
      expect((assistant.chat.page, page.draft), (page, 'At the win'));
      expect(assistant.shelf.contains(chat), isTrue);
    });

    test('should show what is said until the chat has it', () async {
      await talk();
      await openChat();
      final silent = assistant.talk;

      await hear(spoken);
      final whileTalking = [...?assistant.talk?.value];
      await askForTable();

      expect(silent, isNull);
      expect(whileTalking, const [
        (isUser: true, isRequest: false, text: 'Hi there'),
      ]);
      expect(assistant.talk, isNull);
    });

    for (final (name, end) in [
      ('a hang-up', () async => assistant.hangUpLive()),
      ('the power button', open),
    ]) {
      test('should show a call that Hermes was asked nothing in after '
          '$name', () async {
        stack.gatewayClient.addedMessageId = 1;
        await talk();
        await openChat();
        await hear(spoken);
        final chat = assistant.liveConversationId;

        await end();
        await pumpEventQueue();

        expect(chat, isNotNull);
        expect(assistant.chat.activeConversationId, chat);
      });
    }

    test('should not take the user away from what they do after such a '
        'call', () async {
      stack.gatewayClient.addedMessageId = 1;
      await talk();
      await openChat();
      await hear(spoken);

      assistant
        ..openConversation('dinner')
        ..hangUpLive();
      await pumpEventQueue();

      expect(assistant.chat.activeConversationId, 'dinner');
    });

    test('should keep the bubble while such a call is saved', () async {
      final saving = Completer<void>();
      stack.gatewayClient
        ..addedMessageId = 1
        ..pendingAddedLines = saving;
      await talk();
      await hear(spoken);

      assistant.hangUpLive();
      await pumpEventQueue();
      final whileSaving = platform.renders.last;
      saving.complete();
      await pumpEventQueue();
      final afterwards = platform.renders.last;

      for (final frame in [whileSaving, afterwards]) {
        expect(frame.live, isNull);
        expect(frame.keepsBubble, isTrue);
        expect(frame.title, isNotNull);
      }
    });

    test('should leave no bubble after a call in which nothing was '
        'said', () async {
      await talk();

      assistant.hangUpLive();
      await pumpEventQueue();

      expect(platform.renders.last.live, isNull);
      expect(platform.renders.last.title, isNull);
    });

    test('should tell Apollo what is said and once the chat has it', () async {
      final saving = Completer<void>();
      stack.gatewayClient
        ..addedMessageId = 1
        ..pendingAddedLines = saving;
      final before = assistant.liveTalk.value;
      await talk();
      final silent = assistant.liveTalk.value;
      await hear(spoken);
      final chat = assistant.liveConversationId;

      assistant.hangUpLive();
      await pumpEventQueue();
      final unsaved = assistant.liveTalk.value;
      saving.complete();
      await pumpEventQueue();

      expect(before, isNull);
      expect((silent?.conversationId, silent?.hasLines), (chat, false));
      expect((unsaved?.conversationId, unsaved?.hasLines), (chat, true));
      expect(unsaved?.lines, same(silent?.lines));
      expect(unsaved?.isSaved, isFalse);
      expect(assistant.liveTalk.value?.isSaved, isTrue);
    });

    test('should tell Apollo nothing after a silent call', () async {
      await talk();

      assistant.hangUpLive();
      await pumpEventQueue();

      expect(assistant.liveTalk.value, isNull);
    });

    test('should tell Apollo of the next call although the last one is not '
        'saved yet', () async {
      final saving = Completer<void>();
      stack.gatewayClient
        ..addedMessageId = 1
        ..pendingAddedLines = saving;
      await talk();
      await hear(spoken);
      assistant.hangUpLive();
      await pumpEventQueue();

      voice = FakeVoiceCall();
      await talk();
      saving.complete();
      await pumpEventQueue();

      final talking = assistant.liveTalk.value;
      expect(talking?.conversationId, assistant.liveConversationId);
      expect(talking?.hasLines, isFalse);
    });

    test('should show nothing said in the chat of another call', () async {
      await talk();
      await openChat();
      await hear(spoken);

      assistant.openConversation('dinner');

      expect(assistant.talk, isNull);
    });

    test('should end with the power button, which keeps the card', () async {
      await talk();
      final chat = await askForTable();
      await openChat();

      await open();

      expect((assistant.isLive, voice.hangUps), (false, 1));
      expect(
        (assistant.isOpen, assistant.chat.activeConversationId),
        (true, chat),
      );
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
      (
        const CallRefused(providerMessage: 'Not in your country.'),
        'OpenAI didn’t start Live. Not in your country.',
      ),
      (const CallRefused(), 'OpenAI didn’t start Live'),
      (
        const ConnectionLost(),
        'Live lost its connection to OpenAI. Check the device’s internet.',
      ),
      (
        const CallUnavailable(),
        'Live couldn’t start. Check the device’s internet.',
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

    test('should say when the device itself is offline', () async {
      await talk();
      stack.gatewayClient.emitConnectionState(
        ChatGatewayConnectionState.disconnected,
      );
      await pumpEventQueue();

      await hear(const CallEnded(ConnectionLost()));
      await open(resume: true);

      expect(
        assistant.liveNotice?.text,
        'Live ended because the device lost its connection',
      );
    });

    test('should say it in the card that is still open', () async {
      await tapLive();

      await hear(const CallEnded(NotSignedIn()));

      expect(platform.sheetOpenings, 0);
      expect(assistant.liveNotice, isNotNull);
      expect(assistant.isLive, isFalse);
    });

    test('should wait with the reason while the device is locked', () async {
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

    test('should say that it went quiet, without a card', () async {
      await talk();

      await hear(const CallEnded(WentQuiet(Duration(minutes: 1))));

      expect(platform.messages, ['Live hung up after 1 quiet minute']);
      expect(platform.sheetOpenings, 0);
      expect((bubble(), assistant.liveNotice), (null, null));
    });

    test('should say in the open card that it went quiet', () async {
      await talk();
      await android(const BubbleTouched(BubbleGesture.toggleChat));
      await open(resume: true);

      await hear(const CallEnded(WentQuiet(Duration(minutes: 2))));

      expect(assistant.liveNotice?.title, 'Live hung up after 2 quiet minutes');
      expect(platform.messages, isEmpty);
    });

    test('should open no card when it was hung up', () async {
      await talk();

      microphone.emit(const LiveHangUpRequested());
      await pumpEventQueue();

      expect(platform.sheetOpenings, 0);
      expect((bubble(), assistant.liveNotice), (null, null));
    });

    test('should leave Hermes to work on with the device', () async {
      await talk();
      final chat = await askForTable();

      await hear(const CallEnded(WentQuiet(Duration(minutes: 2))));

      expect(platform.renders.last.mood, AssistantMood.working);
      expect(assistant.screenConversationId, chat);
      expect(assistant.needsConnection, isTrue);
    });
  });

  test('should not interrupt Hermes on the device when the call ends after '
      'something was added', () async {
    await talk();
    final chat = await askForTable();
    await say(const RequestHandedOver(id: 'three', text: 'Make it three.'));
    final added = await record();
    final action = control.pendingAction = Completer();
    await hermes(
      ChatAndroidActionEvent(
        requestId: 'open',
        conversationId: chat,
        action: const OpenAppAction('Clock'),
      ),
    );

    await hear(const CallEnded(WentQuiet(Duration(minutes: 2))));
    action.complete(control.result);
    await pumpEventQueue();

    expect(assistant.isLive, isFalse);
    expect(control.performed.single.task, added.clientMessageId);
    expect(control.ends, 0);
    expect(stack.gatewayClient.androidReports.single.error, isNull);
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

    test('should end it when the device is unpaired', () async {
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
