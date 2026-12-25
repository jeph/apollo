import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/chat_shelf.dart';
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
import '../../support/appearance_fakes.dart';
import '../../support/assistant_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/live_fakes.dart';
import '../../support/phone_control_fakes.dart';
import '../../support/speech_fakes.dart';

void main() {
  late TestChatStack stack;
  late FakeAssistantPlatform platform;
  late FakeLiveMicrophone microphone;
  late MemoryLiveIntroductionRepository introduction;
  late FakeVoiceCall voice;
  late LiveSettings settings;
  late AssistantController assistant;

  final live = find.byTooltip('Talk live');
  final share = find.byTooltip('Share screen').hitTestable();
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
    final timers = FakeTimers();
    assistant = AssistantController(
      createChat: stack.controller.createView,
      platform: platform,
      input: FakeSpeechInput(),
      output: FakeSpeechOutput(),
      recorder: FakeVoiceRecorder(),
      preferences: MemoryAssistantPreferencesRepository(handsFree),
      isPaired: () => true,
      shelf: await ChatShelf.load(MemoryChatShelfRepository()),
      appearance: AppearanceController(
        repository: MemoryAppearanceRepository(),
      ),
      phoneControl: FakePhoneControl(),
      phoneControlPreferences: MemoryPhoneControlPreferencesRepository(),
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
    ..currentState = (
      selected: true,
      screenAccess: true,
      microphone: false,
      open: true,
    );

  group('The Live button', () {
    testWidgets('should give way to sending what was typed', (tester) async {
      await open(tester);
      expect(live, findsOneWidget);
      expect(find.byTooltip('Talk'), findsNothing);

      await tester.enterText(composer, 'Find a table');
      await settle(tester);
      final whileTyping = (live.evaluate().length, send.evaluate().length);
      await tester.enterText(composer, '');
      await settle(tester);

      expect(whileTyping, (0, 1));
      expect(live, findsOneWidget);
      expect(send, findsNothing);
    });

    testWidgets('should stay beside the stop button while Hermes works', (
      tester,
    ) async {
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
          timestamp: stack.clock.now(),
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

      await tap(tester, find.byTooltip('Stop starting Live'));

      expect(microphone.isHeld, isFalse);
      expect(live, findsOneWidget);
    });
  });

  testWidgets('should leave the microphone to dictation while Hermes is too '
      'old for Live', (tester) async {
    stack.gatewayClient
      ..canStartLive = false
      ..emitConnectionState(ChatGatewayConnectionState.connected);
    await open(tester);
    final whileConnected = (
      live.evaluate().length,
      find.byTooltip('Talk').evaluate().length,
    );
    stack.gatewayClient.emitConnectionState(
      ChatGatewayConnectionState.disconnected,
    );
    await settle(tester);

    expect(whileConnected, (0, 1));
    expect(live, findsNothing);
    expect(find.byTooltip('Talk'), findsOneWidget);
  });

  group('The button for sharing the screen', () {
    testWidgets('should give way to sending what was typed', (tester) async {
      await open(tester);
      expect(share, findsOneWidget);

      await tester.enterText(composer, 'Find a table');
      await settle(tester);

      expect(share, findsNothing);
      expect(send, findsOneWidget);
    });

    testWidgets('should give way while a call is starting', (tester) async {
      await open(tester);

      await tap(tester, share);

      expect(microphone.holds, 1);
      expect(share, findsNothing);
    });

    testWidgets('should come below the words that no longer fit beside it', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      tester.view.physicalSize =
          const Size(320, 640) * tester.view.devicePixelRatio;
      await open(tester);
      final field = tester.getRect(composer);
      expect(tester.getRect(share).top, greaterThanOrEqualTo(field.bottom));

      await tester.showKeyboard(composer);
      tester.testTextInput.enterText('Find a table');
      await settle(tester);

      expect(tester.getRect(composer).topLeft, field.topLeft);
      expect(send, findsOneWidget);
    });
  });

  group('Before the first call', () {
    testWidgets('should first explain what was tapped', (tester) async {
      introduction.isAccepted = false;
      await open(tester);
      final voicePoint = find.textContaining('Your voice goes');
      final screenPoint = find.textContaining('Share your screen');

      await tap(tester, live);
      final afterLive =
          tester.getTopLeft(voicePoint).dy < tester.getTopLeft(screenPoint).dy;
      await tap(tester, find.text('Not now'));
      await tap(tester, share);
      final afterShare =
          tester.getTopLeft(voicePoint).dy < tester.getTopLeft(screenPoint).dy;
      await tap(tester, find.text('Share screen'));

      expect((afterLive, afterShare), (true, false));
      expect(microphone.holds, 1);
    });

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
      voice.emit(const CallEnded(UsedUp()));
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
