import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_live.dart';
import 'package:apollo/assistant/presentation/assistant_sheet.dart';
import 'package:apollo/assistant/presentation/live_question_sheet.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/live/data/hermes_live_chat.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/live_settings.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../live/domain/fake_live_microphone.dart';
import '../../live/domain/fake_screen_reader.dart';
import '../../live/domain/fake_screen_share.dart';
import '../../live/domain/fake_telling_judge.dart';
import '../../live/domain/fake_timers.dart';
import '../../live/domain/fake_voice_call.dart';
import '../../support/assistant_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/live_fakes.dart';

void main() {
  late TestChatStack stack;
  late FakeAssistantPlatform platform;
  late FakeLiveMicrophone microphone;
  late MemoryLiveIntroductionRepository introduction;
  late FakeVoiceCall voice;
  late FakeTimers timers;
  late LiveSettings settings;
  late AssistantController assistant;

  final live = find.text('Live');
  final send = find.byTooltip('Send message');
  final composer = find.byKey(const ValueKey('chat-composer-input'));

  setUp(usePhoneSize);
  setUp(() async {
    stack = await TestChatStack.open();
    platform = FakeAssistantPlatform();
    microphone = FakeLiveMicrophone();
    introduction = MemoryLiveIntroductionRepository(isAccepted: true);
    voice = FakeVoiceCall();
    settings = await LiveSettings.load(MemoryLivePreferencesRepository());
    timers = FakeTimers();
    assistant = await buildTestAssistant(
      stack,
      platform,
      live: AssistantLive(
        platform: platform,
        microphone: microphone,
        service: stack.service,
        introduction: introduction,
        screen: (share: FakeScreenShare(), reader: FakeScreenReader()),
        openChat: (conversationId) => HermesLiveChat.open(
          service: stack.service,
          idGenerator: stack.idGenerator,
          conversationId: conversationId,
          startTimer: timers.start,
          describeStep: (step) => step.toolName ?? '',
        ),
        createVoice: (_) => voice,
        judge: FakeTellingJudge(),
        settings: settings,
        startTimer: timers.start,
        now: () => DateTime(2026, 12, 24, 9),
        agentName: () => 'Apollo',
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

  Future<void> settle(WidgetTester tester) async {
    await settleLiveStreams(tester, settleAnimations: false);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> open(WidgetTester tester) async {
    platform.emit(const AssistantOpened(resume: false));
    await tester.pumpWidget(
      MaterialApp(
        theme: ApolloTheme.light(),
        home: AssistantSheet(controller: assistant, onOpenApp: () {}),
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder button) async {
    await tester.tap(button);
    await settle(tester);
  }

  void refuseMicrophone(MicrophonePermission refusal) => platform
    ..microphoneRefusal = refusal
    ..currentState = (selected: true, screenAccess: true, microphone: false);

  /// The bubble of the call was at [bubbleX] on a screen that is 390 wide.
  Future<void> openInCall(WidgetTester tester, {double bubbleX = 370}) async {
    await tester.runAsync(() async {
      await assistant.startLive();
      await pumpEventQueue();
      voice.emit(const CallReady());
      platform.emit(const BubbleTouched(BubbleGesture.toggleChat));
      await pumpEventQueue();
    });
    final ratio = tester.view.devicePixelRatio;
    platform
      ..entrance = (
        bubble: 7,
        from: (centerX: bubbleX * ratio, centerY: 500 * ratio, diameter: 64),
      )
      ..emit(const AssistantOpened(resume: true));
    await tester.pumpWidget(
      MaterialApp(
        theme: ApolloTheme.light(),
        home: AssistantSheet(controller: assistant, onOpenApp: () {}),
      ),
    );
    await settle(tester);
  }

  group('The card during a call', () {
    const buttons = [
      'Live call',
      'Turn chat off',
      'Mute',
      'Share screen',
      'Hang up',
    ];
    List<double> places(WidgetTester tester) => [
      for (final button in buttons)
        tester.getCenter(find.bySemanticsLabel(button)).dx,
    ];

    testWidgets('should have the bubble at the right, where it was', (
      tester,
    ) async {
      await openInCall(tester);

      expect(places(tester), [352, 293, 236, 179, 36]);
      expect(find.bySemanticsLabel('All chats'), findsNothing);
      expect(live, findsNothing);
    });

    testWidgets('should have the bubble at the left, where it was', (
      tester,
    ) async {
      await openInCall(tester, bubbleX: 20);

      expect(places(tester), [38, 97, 154, 211, 354]);
    });

    testWidgets('should fit on a narrow phone with large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      tester.view.physicalSize =
          const Size(320, 640) * tester.view.devicePixelRatio;

      await openInCall(tester, bubbleX: 310);

      final [_, _, _, screen, hangUp] = places(tester);
      expect(screen - hangUp, greaterThanOrEqualTo(48));
    });

    testWidgets('should not bring the keyboard, not even when it ends', (
      tester,
    ) async {
      await openInCall(tester);
      final atFirst = tester.testTextInput.isVisible;

      await tap(tester, find.bySemanticsLabel('Hang up'));

      expect((atFirst, tester.testTextInput.isVisible), (false, false));
      expect(assistant.isLive, isFalse);
      expect(find.bySemanticsLabel('All chats'), findsOneWidget);
    });

    testWidgets('should mute the user, but not the voice', (tester) async {
      await openInCall(tester);

      await tap(tester, find.bySemanticsLabel('Mute'));

      expect((voice.isMuted, voice.isAudible), (true, true));
      expect(find.bySemanticsLabel('Unmute'), findsOneWidget);
    });

    testWidgets('should fold with its chat button', (tester) async {
      await openInCall(tester);
      final closes = platform.closes;

      await tap(tester, find.bySemanticsLabel('Turn chat off'));

      expect(platform.closes, closes + 1);
      expect((assistant.isLive, assistant.isLiveChatOn), (true, false));
    });

    testWidgets('should fold with a tap on the bubble, and stay on', (
      tester,
    ) async {
      await openInCall(tester);
      final closes = platform.closes;

      await tap(tester, find.bySemanticsLabel('Live call'));

      expect(platform.closes, closes + 1);
      expect((assistant.isLive, assistant.isLiveChatOn), (true, true));
    });

    testWidgets('should hang up with the bubble on the X', (tester) async {
      await openInCall(tester);

      final finger = await tester.startGesture(
        tester.getCenter(find.bySemanticsLabel('Live call')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await finger.moveTo(const Offset(195, 780));
      await settle(tester);
      await finger.up();
      await settle(tester);

      expect(platform.dismissals, 1);
    });

    testWidgets('should show what both say as they say it', (tester) async {
      await openInCall(tester);

      voice.emit(
        const UserSaid(turnId: 'user', text: 'Olá, how’s', isFinal: false),
      );
      await settle(tester);
      final atFirst = find.text('Olá, how’s').evaluate().length;
      voice
        ..emit(
          const UserSaid(
            turnId: 'user',
            text: 'Olá, how’s it going? 👋',
            isFinal: true,
          ),
        )
        ..emit(
          const VoiceSaid(
            turnId: 'voice',
            text: 'Doing well.',
            turn: VoiceTurn.finished,
          ),
        );
      await settle(tester);

      expect(atFirst, 1);
      expect(find.text('Olá, how’s it going? 👋'), findsOneWidget);
      expect(find.text('Doing well.'), findsOneWidget);
    });

    testWidgets('should keep the call going while the user types', (
      tester,
    ) async {
      await openInCall(tester);
      for (var i = 0; i < 4; i++) {
        timers.elapse(longestQuiet - const Duration(seconds: 1));
        await tester.enterText(composer, 'A table for ${i + 1}');
        await settle(tester);
      }
      final whileTyping = assistant.isLive;

      timers.elapse(longestQuiet);
      await settle(tester);

      expect((whileTyping, assistant.isLive), (true, false));
      expect(find.text('Live hung up after 2 quiet minutes'), findsOneWidget);
      expect(assistant.chat.page.draft, 'A table for 4');
    });
  });

  group('The Live button', () {
    testWidgets('should start a call without sending the draft', (
      tester,
    ) async {
      await open(tester);
      await tester.enterText(composer, 'Find a table');
      await settle(tester);

      await tap(tester, live);

      expect(microphone.holds, 1);
      expect(stack.gatewayClient.sentMessages, isEmpty);
      expect(assistant.chat.page.draft, 'Find a table');
    });

    testWidgets('should fit on a narrow phone with large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      tester.view.physicalSize =
          const Size(320, 640) * tester.view.devicePixelRatio;

      await open(tester);

      final button = tester.getRect(live);
      expect(button.left, greaterThan(0));
      expect(button.right, lessThan(320));
      await tap(tester, live);
      expect(tester.getRect(find.text('Cancel')).right, lessThan(320));
    });

    testWidgets('should start a call while Hermes works', (tester) async {
      await open(tester);
      await tester.enterText(composer, 'Find a table');
      await settle(tester);
      await tap(tester, send);
      final sent = stack.gatewayClient.sentMessages.single;
      stack.gatewayClient.emitEvent(
        ChatTurnEvent(
          conversationId: sent.conversationId,
          status: ChatTurnStatus.started,
          clientMessageId: sent.clientMessageId,
        ),
      );
      await settle(tester);

      expect(find.byTooltip('Stop response'), findsOneWidget);
      await tap(tester, live);
      expect(microphone.holds, 1);
    });

    testWidgets('should give up on a call that is still starting', (
      tester,
    ) async {
      await open(tester);
      await tap(tester, live);
      expect(microphone.isHeld, isTrue);

      await tap(tester, find.text('Cancel'));

      expect(microphone.isHeld, isFalse);
      expect(live, findsOneWidget);
    });
  });

  group('Before the first call', () {
    testWidgets('should explain Live and keep the draft for later', (
      tester,
    ) async {
      introduction.isAccepted = false;
      await open(tester);
      await tap(tester, live);
      expect(find.textContaining('straight to OpenAI'), findsOneWidget);
      expect(tester.testTextInput.hasAnyClients, isFalse);

      await tap(tester, find.text('Not now'));

      expect(composer, findsOneWidget);
      expect(find.text('Start Live'), findsNothing);
      expect(microphone.holds, 0);
    });

    testWidgets('should start from its button', (tester) async {
      introduction.isAccepted = false;
      await open(tester);
      await tap(tester, live);

      await tap(tester, find.text('Start Live'));

      expect(microphone.holds, 1);
    });

    testWidgets('should ask for the microphone again after a refusal', (
      tester,
    ) async {
      refuseMicrophone(MicrophonePermission.denied);
      await open(tester);
      await tap(tester, live);

      await tap(tester, find.text('Allow'));

      expect(platform.microphoneRequests, 2);
    });

    testWidgets('should lead to the settings when Android no longer asks', (
      tester,
    ) async {
      refuseMicrophone(MicrophonePermission.blocked);
      await open(tester);
      await tap(tester, live);

      await tap(tester, find.text('Open settings'));

      expect(platform.appSettingsOpenings, 1);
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

    testWidgets('should have no keyboard until it falls back to text', (
      tester,
    ) async {
      await open(tester);
      final typesWhileStarting = tester.testTextInput.hasAnyClients;
      voice.emit(CallEnded(UsedUp(resetsAt: DateTime(2026, 12, 24, 14, 5))));
      await settle(tester);

      expect(typesWhileStarting, isFalse);
      expect(tester.testTextInput.hasAnyClients, isTrue);
      expect(find.textContaining('used up'), findsOneWidget);
    });

    testWidgets('should have no keyboard over the introduction', (
      tester,
    ) async {
      introduction.isAccepted = false;
      await open(tester);
      final typesMeanwhile = tester.testTextInput.hasAnyClients;

      await tap(tester, find.text('Not now'));

      expect(typesMeanwhile, isFalse);
      expect(tester.testTextInput.hasAnyClients, isTrue);
    });

    group('in Apollo', () {
      Future<void> ask(WidgetTester tester) async {
        platform.emit(const AssistantRequestedInApp());
        await tester.pumpWidget(
          MaterialApp(
            theme: ApolloTheme.light(),
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    unawaited(showLiveQuestion(context, assistant)),
                child: const Text('Apollo'),
              ),
            ),
          ),
        );
        await settle(tester);
        await tap(tester, find.text('Apollo'));
      }

      testWidgets('should explain Live before it starts', (tester) async {
        introduction.isAccepted = false;
        await ask(tester);

        await tap(tester, find.text('Start Live'));

        expect(microphone.holds, 1);
        expect(find.text('Start Live'), findsNothing);
      });

      testWidgets('should say why there is no call until it is put away', (
        tester,
      ) async {
        platform.showsBubble = false;
        await ask(tester);
        expect(find.text('Live needs its bubble'), findsOneWidget);

        await tap(tester, find.text('Allow'));
        expect(find.text('Live needs its bubble'), findsOneWidget);
        await tester.tapAt(const Offset(20, 20));
        await settle(tester);

        expect(find.text('Live needs its bubble'), findsNothing);
        expect(find.text('Apollo'), findsOneWidget);
        expect(assistant.liveNotice, isNull);
      });
    });
  });
}
