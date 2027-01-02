import 'dart:async';

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_live.dart';
import 'package:apollo/assistant/presentation/assistant_surface.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/new_conversation_screen.dart';
import 'package:apollo/live/data/hermes_live_chat.dart';
import 'package:apollo/live/domain/live_settings.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../live/domain/fake_headset.dart';
import '../../live/domain/fake_live_microphone.dart';
import '../../live/domain/fake_telling_judge.dart';
import '../../live/domain/fake_timers.dart';
import '../../live/domain/fake_voice_call.dart';
import '../../support/assistant_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/live_fakes.dart';

void main() {
  const hint = 'What you and Apollo say appears here';
  late TestChatStack stack;
  late FakeAssistantPlatform platform;
  late FakeVoiceCall voice;
  late AssistantController assistant;

  final greeting = find.byType(NewConversationScreen);
  final composer = find.byKey(const ValueKey('chat-composer-input'));

  setUp(usePhoneSize);
  setUp(() async {
    stack = await TestChatStack.open();
    platform = FakeAssistantPlatform();
    voice = FakeVoiceCall();
    final timers = FakeTimers();
    assistant = await buildTestAssistant(
      stack,
      platform,
      live: AssistantLive(
        platform: platform,
        microphone: FakeLiveMicrophone(),
        headset: FakeHeadset(),
        service: stack.service,
        introduction: MemoryLiveIntroductionRepository(isAccepted: true),
        openChat: (kind, conversationId) => HermesLiveChat.open(
          service: stack.service,
          idGenerator: stack.idGenerator,
          conversationId: conversationId,
          startTimer: timers.start,
          describeStep: (step) => step.toolName ?? '',
          isTranscribed: kind.isTranscribed,
        ),
        createVoice: (_, _) => voice,
        judge: FakeTellingJudge(),
        settings: await LiveSettings.load(MemoryLivePreferencesRepository()),
        startTimer: timers.start,
        now: () => DateTime(2026, 12, 24, 9),
        agentName: () => 'Hermes',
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
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> talkInApollo(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      buildChatShell(stack, assistantController: assistant),
    );
    await tester.runAsync(() async {
      unawaited(assistant.startLive());
      await pumpEventQueue();
      voice.emit(const CallReady());
      await pumpEventQueue();
    });
    await settle(tester);
  }

  Future<void> tapChat(WidgetTester tester) async {
    await tester.runAsync(() async {
      if (!assistant.isLiveChatOn) {
        platform.emit(const BubbleTouched(BubbleGesture.toggleChat));
      }
      platform.emit(const AssistantOpened(resume: true, isInApp: true));
      await AssistantSurface(
        assistant: assistant,
        primary: stack.controller,
      ).openApp();
      platform.emit(const AssistantClosed());
      await pumpEventQueue();
    });
    await settle(tester);
  }

  Future<void> hear(WidgetTester tester, String text) async {
    await tester.runAsync(() async {
      voice.emit(UserSaid(turnId: text, text: text, isFinal: true));
      await pumpEventQueue();
    });
    await settle(tester);
  }

  Future<void> hangUp(WidgetTester tester) async {
    await tester.runAsync(() async {
      assistant.hangUpLive();
      await pumpEventQueue();
    });
    await settle(tester);
  }

  group('The chat of a call in Apollo', () {
    testWidgets('should show what is said before Hermes is asked anything', (
      tester,
    ) async {
      await talkInApollo(tester);
      expect(greeting, findsOne);

      await tapChat(tester);
      expect(greeting, findsNothing);
      expect(find.text(hint), findsOne);

      await hear(tester, 'Hi there');
      await hear(tester, 'How are you?');
      expect(find.text(hint), findsNothing);
      expect(find.text('Hi there'), findsOne);
      expect(find.text('How are you?'), findsOne);
      await hangUp(tester);
    });

    testWidgets('should show what was said once, while it is saved and '
        'afterwards', (tester) async {
      final saving = Completer<void>();
      stack.gatewayClient.pendingAddedLines = saving;
      await talkInApollo(tester);
      await tapChat(tester);
      await hear(tester, 'Hi there');

      final chat = assistant.liveConversationId!;

      await hangUp(tester);
      expect(find.text('Hi there'), findsOne);

      await tester.runAsync(() async {
        saving.complete();
        await pumpEventQueue();
      });
      await settle(tester);
      expect(greeting, findsNothing, reason: 'The chat is not known yet');
      expect(find.text('Hi there'), findsOne);

      await tester.runAsync(() async {
        stack.gatewayClient.emitEvent(
          ChatIncomingMessageEvent(
            IncomingChatMessage(
              conversationId: chat,
              serverMessageId: 1,
              role: ChatMessageRole.user,
              content: 'Hi there',
              createdAt: stack.clock.now(),
            ),
          ),
        );
        await pumpEventQueue();
      });
      await settle(tester);
      expect(stack.controller.activeConversationId, chat);
      expect(find.widgetWithText(SelectableText, 'Hi there'), findsOne);
    });

    testWidgets('should keep a draft when it is asked for again', (
      tester,
    ) async {
      await talkInApollo(tester);
      await tapChat(tester);
      await tester.enterText(composer, 'At the win');

      await tapChat(tester);

      expect(find.text('At the win'), findsOne);
      await hangUp(tester);
    });

    testWidgets('should give way to a new chat', (tester) async {
      await talkInApollo(tester);
      await tapChat(tester);
      await hear(tester, 'Hi there');

      await tester.tap(find.byTooltip('New conversation'));
      await settle(tester);

      expect(greeting, findsOne);
      expect(find.text('Hi there'), findsNothing);
      expect(assistant.isLive, isTrue);
      await hangUp(tester);
    });

    testWidgets('should not show the call in another chat', (tester) async {
      await tester.runAsync(
        () => stack.db.saveConversation(
          Conversation(id: 'trip', updatedAt: stack.clock.now()),
        ),
      );
      await talkInApollo(tester);
      stack.controller.openConversation('trip');
      await hear(tester, 'Hi there');

      expect(find.text('Hi there'), findsNothing);
      expect(find.text(hint), findsNothing);
      await hangUp(tester);
    });
  });
}
