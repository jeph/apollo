import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/assistant/domain/speech.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_row_circle.dart';
import 'package:apollo/assistant/presentation/assistant_sheet.dart';
import 'package:apollo/assistant/presentation/living_bubble.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/voice_recorder.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/chat_connection_banner.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/appearance_fakes.dart';
import '../../support/assistant_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/phone_control_fakes.dart';
import '../../support/speech_fakes.dart';

void main() {
  late TestChatStack stack;
  late FakeAssistantPlatform platform;
  late FakeSpeechInput input;
  late FakeSpeechOutput output;
  late FakeVoiceRecorder recorder;
  late AssistantController assistant;
  late int appOpenings;
  late int lastMessageId;

  /// The card with the conversation, without the row above it.
  final sheet = find
      .ancestor(
        of: find.byType(ChatComposer, skipOffstage: false),
        matching: find.byType(Material),
      )
      .first;
  final bubble = find.byType(BubbleFlight);
  Finder inThread(Finder matching) =>
      find.descendant(of: find.byType(CustomScrollView), matching: matching);
  final composer = find.byKey(const ValueKey('chat-composer-input'));

  setUp(usePhoneSize);
  setUp(() async {
    stack = await TestChatStack.open();
    platform = FakeAssistantPlatform();
    input = FakeSpeechInput();
    output = FakeSpeechOutput();
    recorder = FakeVoiceRecorder();
    appOpenings = 0;
    lastMessageId = 0;
    assistant = AssistantController(
      createChat: stack.controller.createView,
      platform: platform,
      input: input,
      output: output,
      recorder: recorder,
      preferences: MemoryAssistantPreferencesRepository(handsFree),
      isPaired: () => true,
      shelf: await ChatShelf.load(MemoryChatShelfRepository()),
      appearance: AppearanceController(
        repository: MemoryAppearanceRepository(),
      ),
      phoneControl: FakePhoneControl(),
      phoneControlPreferences: MemoryPhoneControlPreferencesRepository(),
    );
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

  Future<void> settle(WidgetTester tester) async {
    await settleLiveStreams(tester, settleAnimations: false);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> open(WidgetTester tester, {bool resume = false}) async {
    platform.emit(AssistantOpened(resume: resume));
    await tester.pumpWidget(
      MaterialApp(
        theme: ApolloTheme.light(),
        darkTheme: ApolloTheme.dark(),
        themeMode: ThemeMode.dark,
        home: AssistantSheet(
          controller: assistant,
          onOpenApp: () => appOpenings++,
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> hear(WidgetTester tester, ListenEvent event) async {
    input.emit(event);
    await settle(tester);
  }

  Future<void> hermes(WidgetTester tester, ChatGatewayEvent event) async {
    stack.gatewayClient.emitEvent(event);
    await settle(tester);
  }

  Future<void> message(
    WidgetTester tester,
    ChatMessageRole role,
    String text,
  ) => hermes(
    tester,
    ChatIncomingMessageEvent(
      IncomingChatMessage(
        conversationId: 'conv-1',
        serverMessageId: ++lastMessageId,
        clientMessageId: role == ChatMessageRole.user
            ? stack.gatewayClient.sentMessages.last.clientMessageId
            : null,
        role: role,
        content: text,
        createdAt: stack.clock.now(),
      ),
    ),
  );

  Future<void> turn(WidgetTester tester, ChatTurnStatus status) => hermes(
    tester,
    ChatTurnEvent(
      conversationId: 'conv-1',
      status: status,
      clientMessageId: stack.gatewayClient.sentMessages.last.clientMessageId,
      timestamp: stack.clock.now(),
    ),
  );

  Future<void> talk(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Talk'));
    await settle(tester);
  }

  Future<void> ask(WidgetTester tester, String question) async {
    if (!input.isListening) await talk(tester);
    await hear(tester, Heard(question));
    await message(tester, ChatMessageRole.user, question);
    await turn(tester, ChatTurnStatus.started);
  }

  Future<void> answer(WidgetTester tester, String reply) async {
    await message(tester, ChatMessageRole.assistant, reply);
    await turn(tester, ChatTurnStatus.finished);
  }

  Future<void> prompt(
    WidgetTester tester, {
    ChatApprovalPrompt? approval,
    ChatQuestionPrompt? question,
  }) => hermes(
    tester,
    ChatPromptEvent(
      ChatActivePrompt(
        kind: approval == null
            ? ChatPromptKind.question
            : ChatPromptKind.approval,
        promptId: 'prompt:1',
        conversationId: 'conv-1',
        timestamp: stack.clock.now(),
        approval: approval,
        question: question,
      ),
    ),
  );

  void speechIsUnavailable() => input.currentStatus = (
    recognition: SpeechRecognition.unsupported,
    language: '',
  );

  group('The bubble', () {
    testWidgets('should have its place reported in physical pixels', (
      tester,
    ) async {
      tester.view
        ..devicePixelRatio = 2.5
        ..physicalSize = const Size(390 * 2.5, 844 * 2.5)
        ..viewPadding = const FakeViewPadding(bottom: 24 * 2.5);
      await open(tester);
      final seat = platform.renders.last.seat!;
      final place = tester.getRect(bubble);
      expect(seat.centerX, closeTo(place.center.dx * 2.5, 0.01));
      expect(seat.centerY, closeTo(place.center.dy * 2.5, 0.01));
      expect(seat.diameter, 52 * 2.5);
    });

    testWidgets('should report its place again when the sheet is dragged', (
      tester,
    ) async {
      await open(tester);
      final before = platform.renders.last.seat!;
      final drag = await tester.startGesture(
        tester.getCenter(find.text('Ask Apollo')),
      );
      await drag.moveBy(const Offset(0, 30));
      await drag.moveBy(const Offset(0, 40));
      await tester.pump();
      final place = tester.getCenter(bubble);
      expect(place.dy, greaterThan(before.centerY + 30));
      expect(platform.renders.last.seat!.centerY, closeTo(place.dy, 0.01));
      await drag.up();
      await settle(tester);
    });

    testWidgets('should start where Android drew it and only then replace '
        'it', (tester) async {
      platform
        ..entrance = (
          bubble: 7,
          from: (centerX: 360, centerY: 300, diameter: 60),
        )
        ..emit(const AssistantOpened(resume: false));
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.dark(),
          home: AssistantSheet(controller: assistant, onOpenApp: () {}),
        ),
      );
      expect(platform.takeovers, 0);
      await tester.pump();
      await tester.pump();
      expect(platform.takeovers, 1);
      final picture = find.byType(LivingBubble);
      final start = tester.getRect(picture);
      expect(start.center.dx, closeTo(360, 0.5));
      expect(start.center.dy, closeTo(300, 0.5));
      expect(start.width, closeTo(60, 0.5));
      double outline() => tester
          .widget<AnimatedOpacity>(
            find
                .descendant(
                  of: find.bySemanticsLabel('New chat'),
                  matching: find.byType(AnimatedOpacity),
                )
                .first,
          )
          .opacity;
      expect(outline(), 0);
      await tester.pump(const Duration(milliseconds: 300));
      expect(outline(), 0);
      await settle(tester);
      expect(outline(), 1);
      expect(
        tester.getCenter(picture),
        offsetMoreOrLessEquals(tester.getCenter(bubble)),
      );
    });
  });

  group('The text field', () {
    testWidgets('should have the keyboard in a new chat only', (tester) async {
      await open(tester);
      expect(tester.testTextInput.hasAnyClients, isTrue);
      await ask(tester, 'Which stop?');
      expect(tester.testTextInput.hasAnyClients, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      platform.emit(const AssistantClosed());
      await open(tester, resume: true);
      expect(tester.testTextInput.hasAnyClients, isFalse);
    });

    testWidgets('should take text again after another new chat', (
      tester,
    ) async {
      await open(tester);
      platform.emit(const AssistantOpened(resume: false));
      await settle(tester);
      tester.testTextInput.enterText('Which stop?');
      await settle(tester);
      expect(assistant.chat.page.draft, 'Which stop?');
    });

    testWidgets('should let spoken words be sent with one tap', (tester) async {
      await open(tester);
      expect(find.byTooltip('Send message'), findsNothing);
      await talk(tester);
      expect(find.byTooltip('Stop listening'), findsOneWidget);
      await tester.tap(find.byTooltip('Send message'));
      expect(input.finishes, 0);

      await hear(tester, const HeardPartial('Which stop'));
      expect(find.text('Which stop'), findsOneWidget);
      await tester.tap(find.byTooltip('Send message'));
      await settle(tester);
      expect(input.finishes, 1);
      expect(stack.gatewayClient.sentMessages, isEmpty);

      await hear(tester, const Heard('Which stop has the view?'));
      expect(
        stack.gatewayClient.sentMessages.single.text,
        'Which stop has the view?',
      );
      expect(composer, findsOneWidget);
      expect(find.byTooltip('Talk'), findsOneWidget);
    });

    testWidgets('should keep the spoken words after its microphone is '
        'switched off', (tester) async {
      await open(tester);
      await talk(tester);
      await hear(tester, const HeardPartial('Which stop'));
      await tester.tap(find.byTooltip('Stop listening'));
      await hear(tester, const Heard('Which stop?'));
      expect(find.text('Which stop?'), findsOneWidget);
      expect(stack.gatewayClient.sentMessages, isEmpty);
    });

    testWidgets('should say when the microphone is on and hears the user', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('Microphone is on'), findsNothing);

      await talk(tester);
      expect(find.text('Turning on the microphone'), findsOneWidget);

      await hear(tester, const SoundLevel(0));
      expect(find.text('Microphone is on'), findsOneWidget);

      input.emit(const SoundLevel(0.8));
      await tester.pump();
      await tester.pump();
      expect(find.text('Hearing you'), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Hearing you'), findsOneWidget);

      await hear(tester, const SoundLevel(0.1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Microphone is on'), findsOneWidget);

      await tester.tap(find.byTooltip('Stop listening'));
      await settle(tester);
      expect(find.text('Microphone is on'), findsNothing);
      await hear(tester, const ListenFailed(ListenFailure.silence));
    });

    testWidgets('should stop listening when the user types', (tester) async {
      await open(tester);
      await talk(tester);
      await hear(tester, const HeardPartial('Which stop'));
      await tester.enterText(composer, 'Which stops');
      await settle(tester);
      expect(input.isListening, isFalse);
      expect(find.text('Which stops'), findsOneWidget);
    });

    testWidgets('should interrupt a reply with its microphone', (tester) async {
      await open(tester);
      await ask(tester, 'Which stop?');
      await answer(tester, 'Portas do Sol');
      expect(output.isSpeaking, isTrue);
      await tester.tap(find.byTooltip('Interrupt'));
      await settle(tester);
      expect(output.isSpeaking, isFalse);
      expect(input.isListening, isTrue);
    });

    testWidgets('should stop the work of Hermes', (tester) async {
      await open(tester);
      await ask(tester, 'Which stop?');
      await tester.tap(find.byTooltip('Stop response'));
      await settle(tester);
      expect(stack.gatewayClient.stopRequests, ['conv-1']);
    });
  });

  group('The conversation', () {
    testWidgets('should show words live and then as a message', (tester) async {
      await open(tester);
      await talk(tester);
      await hear(tester, const HeardPartial('Which stop has'));
      expect(find.text('Which stop has'), findsOneWidget);
      expect(find.byTooltip('Open in Apollo'), findsNothing);
      await ask(tester, 'Which stop has the river view?');
      expect(
        inThread(find.text('Which stop has the river view?')),
        findsOneWidget,
      );
      expect(find.byTooltip('Open in Apollo'), findsOneWidget);
      await answer(tester, 'Get off at **Portas do Sol**.');
      expect(inThread(find.textContaining('Portas do Sol')), findsOneWidget);
    });

    testWidgets('should grow with the replies and then scroll', (tester) async {
      await open(tester);
      final empty = tester.getSize(sheet).height;
      await ask(tester, 'Which stop?');
      await answer(tester, 'Portas do Sol');
      final short = tester.getSize(sheet).height;
      expect(short, greaterThan(empty));
      await message(
        tester,
        ChatMessageRole.assistant,
        List.filled(80, 'The terrace looks out over the river.').join('\n\n'),
      );
      final long = tester.getRect(sheet);
      expect(long.height, greaterThan(short));
      expect((long.top, long.bottom), (8 + 62 + 5, 844));
      final history = tester.widget<CustomScrollView>(
        find.byType(CustomScrollView),
      );
      expect(history.controller!.position.maxScrollExtent, greaterThan(0));
    });

    testWidgets('should return to the latest message after a new question', (
      tester,
    ) async {
      await open(tester);
      await ask(tester, 'Which stop?');
      await answer(
        tester,
        List.filled(80, 'The terrace looks out over the river.').join('\n\n'),
      );
      final position = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!
          .position;
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 300));
      await settle(tester);
      expect(position.pixels, greaterThan(0));
      await tester.enterText(composer, 'Thanks');
      await settle(tester);
      await tester.tap(find.byTooltip('Send message'));
      await settle(tester);
      expect(position.pixels, 0);
    });

    testWidgets('should dim the words that have not been read aloud', (
      tester,
    ) async {
      await open(tester);
      await ask(tester, 'Which stop?');
      await answer(tester, 'Get off at Portas do Sol.');
      output.emit(const Speaking(4, 7));
      await settle(tester);
      final reply = tester.widget<Text>(
        find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              widget.textSpan?.toPlainText() == 'Get off at Portas do Sol.' &&
              (widget.textSpan! as TextSpan).children?.length == 1,
        ),
      );
      final span = reply.textSpan! as TextSpan;
      expect(span.text, 'Get off');
      expect((span.children!.single as TextSpan).text, ' at Portas do Sol.');
      output.emit(const Spoken());
      await settle(tester);
      expect(inThread(find.text('Get off at Portas do Sol.')), findsOneWidget);
    });

    testWidgets('should keep formatting instead of guessing the spoken words', (
      tester,
    ) async {
      await open(tester);
      await ask(tester, 'Which stop?');
      await answer(tester, 'Get off at **Portas do Sol**.');
      final before = tester.getSize(sheet);
      output.emit(const Speaking(11, 24));
      await settle(tester);
      expect(tester.getSize(sheet), before);
      expect(find.textContaining('**'), findsNothing);
      final reply = tester.widget<Text>(
        inThread(find.textContaining('Portas do Sol')),
      );
      reply.textSpan!.visitChildren((span) {
        expect(span.style?.color?.a ?? 1, 1);
        return true;
      });
    });

    testWidgets('should run a command approved in the sheet', (tester) async {
      await open(tester);
      await ask(tester, 'Clean up');
      await prompt(
        tester,
        approval: ChatApprovalPrompt(
          command: 'rm -rf build',
          actions: const [
            ChatApprovalAction(
              choice: 'once',
              label: 'Run once',
              style: ChatPromptActionStyle.primary,
            ),
          ],
        ),
      );
      await tester.tap(find.text('Run once'));
      await settle(tester);
      expect(stack.gatewayClient.promptResponses.single.choice, 'once');
    });

    testWidgets('should answer a question typed in the sheet', (tester) async {
      await open(tester);
      await ask(tester, 'Plan a trip');
      await prompt(
        tester,
        question: ChatQuestionPrompt(question: 'Which city?'),
      );
      final field = find.byKey(const ValueKey('question-free-text-input'));
      await tester.showKeyboard(field);
      tester.view.viewInsets = const FakeViewPadding(bottom: 336);
      await tester.enterText(field, 'Lisboa');
      await settle(tester);
      expect(tester.getRect(sheet).bottom, 844 - 336);
      await tester.tap(find.byTooltip('Send answer'));
      await settle(tester);
      expect(stack.gatewayClient.promptResponses.single.text, 'Lisboa');
    });

    testWidgets('should open in the app', (tester) async {
      await open(tester);
      await ask(tester, 'Which stop?');
      await tester.tap(find.byTooltip('Open in Apollo'));
      expect(appOpenings, 1);
    });
  });

  group('Typing', () {
    testWidgets('should line up the text with the buttons beside it', (
      tester,
    ) async {
      await open(tester);
      double middle(Finder finder) => tester.getCenter(finder).dy;
      expect(middle(composer), middle(find.byTooltip('Talk')));

      await tester.enterText(composer, 'Which stop?');
      await settle(tester);
      expect(middle(composer), middle(find.byTooltip('Talk')));
      expect(middle(composer), middle(find.byTooltip('Send message')));
    });

    testWidgets('should stay above the keyboard and send', (tester) async {
      await open(tester);
      tester.view.viewInsets = const FakeViewPadding(bottom: 336);
      await settle(tester);
      expect(tester.getRect(sheet).bottom, 844 - 336);
      await tester.enterText(composer, 'Did my salary arrive?');
      await settle(tester);
      await tester.tap(find.byTooltip('Send message'));
      await settle(tester);
      expect(
        stack.gatewayClient.sentMessages.single.text,
        'Did my salary arrive?',
      );
      expect(composer, findsOneWidget);
    });
  });

  group('Voice messages', () {
    testWidgets('should count the time and send', (tester) async {
      speechIsUnavailable();
      await open(tester);
      await talk(tester);
      expect(find.text('Hermes will transcribe this'), findsOneWidget);
      final shown = find.textContaining(RegExp(r'^0:0\d$'));
      final before = tester.widget<Text>(shown).data!;
      await tester.pump(const Duration(seconds: 4));
      final after = tester.widget<Text>(shown).data!;
      expect(int.parse(after[3]) - int.parse(before[3]), 4);
      await tester.tap(find.byTooltip('Send voice message'));
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
      expect(stack.gatewayClient.sentMessages.single.attachments, [
        recorder.clip,
      ]);
    });

    testWidgets('should be thrown away when cancelled', (tester) async {
      speechIsUnavailable();
      await open(tester);
      await talk(tester);
      await tester.tap(find.byTooltip('Cancel voice message'));
      await settle(tester);
      expect(recorder.discarded, 1);
      expect(composer, findsOneWidget);
      expect(stack.gatewayClient.sentMessages, isEmpty);
    });
  });

  group('Problems', () {
    testWidgets('should offer the microphone and say when it stays blocked', (
      tester,
    ) async {
      platform.currentState = (
        selected: true,
        screenAccess: true,
        microphone: false,
        open: true,
      );
      speechIsUnavailable();
      recorder.access = MicrophoneAccess.denied;
      await open(tester);
      await talk(tester);
      await tester.tap(find.text('Allow'));
      await settle(tester);
      expect(platform.microphoneRequests, 1);
      expect(
        find.text('Turn on the microphone for Apollo in Android’s settings'),
        findsOneWidget,
      );
    });

    testWidgets('should offer screen access after Hermes tried to look', (
      tester,
    ) async {
      platform.currentState = (
        selected: true,
        screenAccess: false,
        microphone: true,
        open: true,
      );
      await open(tester);
      await ask(tester, 'What is this?');
      await hermes(
        tester,
        ChatStepEvent(
          conversationId: 'conv-1',
          step: ActivityStep(
            stepId: 'look',
            kind: ActivityStepKind.tool,
            status: ActivityStepStatus.completed,
            timestamp: stack.clock.now(),
            toolName: 'look_at_screen',
            result: '{"error": "Its screen access is turned off."}',
          ),
        ),
      );
      expect(find.text('Hermes can’t see your screen yet'), findsOneWidget);

      await tester.tap(find.text('Allow'));
      await settle(tester);

      expect(platform.screenAccessRequests, 1);
      expect(
        find.text('Android didn’t allow Hermes to see your screen'),
        findsOneWidget,
      );
    });

    testWidgets('should download a missing language and listen', (
      tester,
    ) async {
      await open(tester);
      await talk(tester);
      await hear(tester, const ListenFailed(ListenFailure.language));
      await tester.tap(find.text('Download'));
      await settle(tester);
      expect(input.downloads, 1);
      expect(input.isListening, isTrue);
    });

    for (final inChat in [false, true]) {
      final place = inChat ? 'an open chat' : 'a new chat';

      Future<Rect> disconnect(WidgetTester tester) async {
        await open(tester);
        if (inChat) {
          await ask(tester, 'Hello');
          await answer(tester, 'Hi');
        }
        final card = tester.getRect(sheet);
        stack.gatewayClient.emitConnectionState(
          ChatGatewayConnectionState.disconnected,
        );
        await settleLiveStreams(tester, settleAnimations: false);
        return card;
      }

      testWidgets('should not mention a short wait for Hermes in $place', (
        tester,
      ) async {
        final card = await disconnect(tester);
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(ChatConnectionLabel), findsNothing);
        expect(tester.getRect(sheet), card);
        expect(stack.delayScheduler.fireNext(), isTrue);
        await settle(tester);
        await tester.pump(const Duration(seconds: 5));
        expect(find.byType(ChatConnectionLabel), findsNothing);
      });

      testWidgets('should tell about a longer wait in $place without moving '
          'the card', (tester) async {
        final card = await disconnect(tester);
        await tester.pump(const Duration(milliseconds: 1100));
        await settle(tester);
        expect(find.text('Connecting…').hitTestable(), findsOneWidget);
        expect(tester.getRect(sheet), card);
        await tester.pump(const Duration(seconds: 4));
        await settle(tester);
        expect(find.text('Connecting…'), findsNothing);
        expect(find.text('Hermes is out of reach'), findsOneWidget);
        expect(tester.getRect(sheet), card);
      });

      testWidgets('should tell about a failed connection at once in $place', (
        tester,
      ) async {
        final card = await disconnect(tester);
        stack.gatewayClient.connectError =
            const ChatGatewayUnavailableException(
              'Offline',
              reason: ChatUnreachableReason.relay,
            );
        expect(stack.delayScheduler.fireNext(), isTrue);
        await settleLiveStreams(tester, settleAnimations: false);
        expect(find.text("Can't reach the relay"), findsOneWidget);
        await settle(tester);
        expect(tester.getRect(sheet), card);
      });
    }

    testWidgets('should reconnect when Hermes is out of reach', (tester) async {
      stack.gatewayClient
        ..connectError = const ChatGatewayUnavailableException('Offline')
        ..emitConnectionState(ChatGatewayConnectionState.disconnected);
      await open(tester);
      await tester.pump(const Duration(seconds: 5));
      await settle(tester);
      expect(find.text('Hermes is out of reach'), findsOneWidget);
      stack.gatewayClient.connectError = null;
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(assistant.chat.connectionSnapshot.isConnected, isTrue);
      expect(find.text('Hermes is out of reach'), findsNothing);
    });
  });

  group('Closing', () {
    final ways = <String, Future<void> Function(WidgetTester)>{
      'a tap outside': (tester) => tester.tapAt(const Offset(195, 100)),
      'the back button': (tester) => tester.binding.handlePopRoute(),
      'a drag down': (tester) =>
          tester.drag(find.text('Ask Apollo'), const Offset(0, 180)),
      'a fling down': (tester) =>
          tester.fling(find.text('Ask Apollo'), const Offset(0, 60), 1500),
    };
    for (final MapEntry(key: name, value: close) in ways.entries) {
      testWidgets('should follow $name', (tester) async {
        await open(tester);
        await close(tester);
        await settle(tester);
        expect(platform.closes, 1);
      });
    }

    testWidgets('should follow a second tap on New chat or All chats', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.bySemanticsLabel('All chats').first);
      await settle(tester);
      expect(platform.closes, 0);
      await tester.tap(find.bySemanticsLabel('All chats').first);
      expect(platform.closes, 1);

      await tester.tap(find.bySemanticsLabel('New chat'));
      await settle(tester);
      expect(platform.closes, 1);
      await tester.tap(find.bySemanticsLabel('New chat'));
      expect(platform.closes, 2);
    });

    group('from the row of chats', () {
      Finder circle(String id) => find.byKey(ValueKey('assistant-row-$id'));
      const between = Offset(AssistantRowCircle.size / 2 + 4.5, 0);

      Future<void> openChats(WidgetTester tester, int count) async {
        final ids = [for (var i = 0; i < count; i++) 'chat-$i'];
        await tester.runAsync(() async {
          for (final id in ids) {
            await stack.conversations.upsert(
              Conversation(
                id: id,
                title: id,
                createdAt: stack.clock.now(),
                updatedAt: stack.clock.now(),
              ),
            );
          }
        });
        await open(tester);
        await tester.runAsync(
          () async => ids.forEach(assistant.openConversation),
        );
        await settle(tester);
      }

      testWidgets('should follow a tap beside or between the chats', (
        tester,
      ) async {
        await openChats(tester, 2);
        final first = tester.getCenter(circle('chat-0'));
        final last = tester.getCenter(circle('chat-1'));

        await tester.tapAt(last + const Offset(80, 0));
        expect(platform.closes, 1);

        await tester.tapAt(first + between);
        expect(platform.closes, 2);

        await tester.tapAt(first);
        await settle(tester);
        expect(platform.closes, 2);
        expect(assistant.chat.activeConversationId, 'chat-0');
      });

      testWidgets('should not follow a sideways drag, which scrolls', (
        tester,
      ) async {
        await openChats(tester, 10);
        final chat = circle('chat-8');
        final before = tester.getCenter(chat);

        await tester.dragFrom(before + between, const Offset(100, 0));
        await settle(tester);

        expect(tester.getCenter(chat).dx, greaterThan(before.dx + 50));
        expect(platform.closes, 0);
      });
    });

    testWidgets('should not follow a short drag', (tester) async {
      await open(tester);
      final before = tester.getRect(sheet);
      await tester.timedDrag(
        find.text('Ask Apollo'),
        const Offset(0, 40),
        const Duration(seconds: 1),
      );
      await settle(tester);
      expect(platform.closes, 0);
      expect(tester.getRect(sheet), before);
    });
  });

  group('The layout', () {
    testWidgets('should not move in when animations are off', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      platform.emit(const AssistantOpened(resume: false));
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.dark(),
          home: AssistantSheet(controller: assistant, onOpenApp: () {}),
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);
      expect(tester.getRect(sheet).bottom, 844);
      await settle(tester);
    });

    testWidgets('should float above the navigation bar of an unfolded phone', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(884, 1104)
        ..viewPadding = const FakeViewPadding(bottom: 24);
      await open(tester);
      final rect = tester.getRect(sheet);
      expect((rect.left, rect.right, rect.bottom), (8, 876, 1104 - 24 - 8));
      expect(platform.renders.last.coversNavigationBar, isFalse);
    });

    testWidgets('should fill the edges of a phone and keep the text field '
        'above the navigation bar', (tester) async {
      tester.view.viewPadding = const FakeViewPadding(bottom: 48);
      await open(tester);
      final rect = tester.getRect(sheet);
      expect((rect.left, rect.right, rect.bottom), (0, 390, 844));
      expect(
        tester.getRect(find.byType(ChatComposer)).bottom,
        lessThanOrEqualTo(844 - 48),
      );
      expect(platform.renders.last.coversNavigationBar, isTrue);
    });

    testWidgets('should not leave room for the navigation bar above the '
        'keyboard', (tester) async {
      tester.view
        ..viewPadding = const FakeViewPadding(bottom: 48)
        ..viewInsets = const FakeViewPadding(bottom: 336);
      await open(tester);
      expect(tester.getRect(sheet).bottom, 844 - 336);
      expect(tester.getRect(find.byType(ChatComposer)).bottom, 844 - 336);
    });

    testWidgets('should follow a phone that is unfolded and folded again', (
      tester,
    ) async {
      await open(tester);
      tester.view.physicalSize = const Size(884, 1104);
      await settle(tester);
      final unfolded = tester.getRect(sheet);
      expect((unfolded.left, unfolded.right, unfolded.bottom), (8, 876, 1096));
      tester.view.physicalSize = const Size(390, 844);
      await settle(tester);
      final folded = tester.getRect(sheet);
      expect((folded.left, folded.right, folded.bottom), (0, 390, 844));
    });

    testWidgets('should fit a narrow phone with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final word = 'Donaudampfschifffahrtsgesellschaftskapitän' * 4;
      await open(tester);
      await talk(tester);
      await hear(tester, HeardPartial(List.filled(20, word).join(' ')));
      await hear(tester, const ListenFailed(ListenFailure.permission));
      await assistant.resolveProblem();
      await settle(tester);
      await ask(tester, word);
      await answer(tester, word);
      await prompt(
        tester,
        approval: ChatApprovalPrompt(command: word, actions: const []),
      );
      final rect = tester.getRect(sheet);
      expect((rect.left, rect.right), (0, 320));
      await hermes(
        tester,
        ChatPromptClosedEvent(
          conversationId: 'conv-1',
          promptId: 'prompt:1',
          kind: ChatPromptKind.approval,
          reason: ChatPromptCloseReason.answered,
          timestamp: stack.clock.now(),
        ),
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 253);
      await settle(tester);
      speechIsUnavailable();
      tester.view.resetViewInsets();
      unawaited(assistant.talk());
      await settle(tester);
      expect(find.byTooltip('Send voice message'), findsOneWidget);
      assistant.cancelRecording();
      await settle(tester);
    });
  });

  group('The height', () {
    const frame = Duration(milliseconds: 16);

    Future<List<double>> tops(WidgetTester tester, {int frames = 40}) async {
      final tops = <double>[];
      for (var i = 0; i < frames; i++) {
        await tester.pump(frame);
        tops.add(tester.getRect(sheet).top);
        expect(tester.getRect(sheet).bottom, closeTo(844, 0.01));
      }
      return tops;
    }

    void expectSoft(List<double> tops, {required double maxStep}) {
      final moved = tops.last - tops.first;
      for (var i = 1; i < tops.length; i++) {
        final step = (tops[i] - tops[i - 1]) * moved.sign;
        expect(step, inInclusiveRange(-0.5, maxStep));
      }
    }

    /// Delivers what is due without letting any time pass.
    Future<void> deliver(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      }
      await tester.pump();
    }

    void receive(String text) => stack.gatewayClient.emitEvent(
      ChatIncomingMessageEvent(
        IncomingChatMessage(
          conversationId: 'conv-1',
          serverMessageId: ++lastMessageId,
          role: ChatMessageRole.assistant,
          content: text,
          createdAt: stack.clock.now(),
        ),
      ),
    );

    /// The events of the assistant come from outside the test's fake time.
    Future<void> waitInVainForKeyboard(WidgetTester tester) => tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 260)),
    );

    final stops = List.filled(4, 'Get off at Portas do Sol.').join('\n\n');

    testWidgets('should rise softly with a reply ', (tester) async {
      await open(tester);
      await ask(tester, 'Which stop?');
      final before = tester.getRect(sheet).top;

      receive(stops);
      await deliver(tester);
      expect(tester.getRect(sheet).top, closeTo(before, 1));
      final question = tester.getTopLeft(inThread(find.text('Which stop?')));
      final heights = await tops(tester);

      expect(heights.last, lessThan(before - 60));
      expectSoft([before, ...heights], maxStep: 25);
      final moved = tester.getTopLeft(inThread(find.text('Which stop?')));
      expect(moved.dy - question.dy, closeTo(heights.last - before, 1));
      await settle(tester);
    });

    testWidgets('should keep rising when more arrives halfway', (tester) async {
      await open(tester);
      await ask(tester, 'Which stop?');
      receive(stops);
      await deliver(tester);
      final first = await tops(tester, frames: 6);
      receive(stops);
      await deliver(tester);
      final second = await tops(tester);

      expectSoft([...first, ...second], maxStep: 40);
      await settle(tester);
    });

    testWidgets('should change softly from the first question to its thread', (
      tester,
    ) async {
      await open(tester);
      await talk(tester);
      await hear(tester, const HeardPartial('Which stop?'));
      final before = tester.getRect(sheet).top;

      input.emit(const Heard('Which stop?'));
      await deliver(tester);
      final heights = [before, ...await tops(tester)];

      expect(assistant.chat.activeConversationId, isNotNull);
      expectSoft(heights, maxStep: 12);
      await settle(tester);
    });

    testWidgets('should shrink softly for a new chat', (tester) async {
      await open(tester);
      await ask(tester, 'Which stop?');
      await answer(tester, stops);
      final before = tester.getRect(sheet).top;

      platform.emit(const AssistantOpened(resume: false));
      await deliver(tester);
      expect(tester.getRect(sheet).top, closeTo(before, 1));
      await waitInVainForKeyboard(tester);
      final heights = await tops(tester);

      expect(heights.last, greaterThan(before + 60));
      expectSoft([before, ...heights], maxStep: 120);
    });

    testWidgets('should move at once and quickly to a chat that was open '
        'before', (tester) async {
      await tester.runAsync(() async {
        for (final (id, text) in [('trip', stops), ('lunch', 'Soup')]) {
          await stack.messages.upsert(
            IncomingChatMessage(
              conversationId: id,
              serverMessageId: 1,
              role: ChatMessageRole.assistant,
              content: text,
              createdAt: stack.clock.now(),
            ),
          );
        }
      });
      await open(tester);
      assistant.openConversation('trip');
      await settle(tester);
      final tall = tester.getRect(sheet).top;
      assistant.openConversation('lunch');
      await settle(tester);
      final short = tester.getRect(sheet).top;
      expect(short, greaterThan(tall + 60));

      assistant.openConversation('trip');
      await tester.pump();
      expect(inThread(find.textContaining('Portas do Sol')), findsWidgets);
      final heights = await tops(tester, frames: 10);

      expect(heights.first, lessThan(short - 10));
      expect(heights.last, closeTo(tall, 3));
      expectSoft([short, ...heights], maxStep: 80);
      await settle(tester);
    });

    testWidgets('should stay when switching between two long chats', (
      tester,
    ) async {
      await tester.runAsync(() async {
        for (final id in ['trip', 'lunch']) {
          for (var i = 1; i <= 12; i++) {
            await stack.messages.upsert(
              IncomingChatMessage(
                conversationId: id,
                serverMessageId: i,
                role: ChatMessageRole.assistant,
                content: stops,
                createdAt: stack.clock.now(),
              ),
            );
          }
        }
      });
      await open(tester);
      assistant.openConversation('trip');
      await settle(tester);
      final before = tester.getRect(sheet).top;

      assistant.openConversation('lunch');
      final heights = await tops(tester, frames: 3);
      await deliver(tester);
      heights.addAll(await tops(tester));

      expect(heights, everyElement(before));
      await settle(tester);
    });

    testWidgets('should reach the status bar with a long chat', (tester) async {
      tester.view.viewPadding = const FakeViewPadding(top: 40);
      await open(tester);
      await ask(tester, 'Which stop?');
      await answer(tester, List.filled(12, stops).join('\n\n'));
      expect(tester.getRect(sheet).top, 48 + 62 + 5);
    });

    testWidgets('should stay above a rising keyboard', (tester) async {
      await open(tester);
      await ask(tester, 'Which stop?');
      await answer(tester, List.filled(12, stops).join('\n\n'));
      for (var inset = 0.0; inset <= 320; inset += 20) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        await tester.pump(frame);
        final rect = tester.getRect(sheet);
        expect(rect.bottom, 844 - inset);
        expect(rect.top, greaterThanOrEqualTo(8));
      }
      await settle(tester);
    });

    testWidgets('should change at once when animations are off', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await open(tester);
      await ask(tester, 'Which stop?');
      final before = tester.getRect(sheet).top;

      receive(stops);
      await deliver(tester);
      final changed = tester.getRect(sheet).top;
      await settle(tester);

      expect(changed, lessThan(before - 60));
      expect(tester.getRect(sheet).top, changed);
    });
  });
}
