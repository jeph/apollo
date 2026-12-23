import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/speech.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_sheet.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/voice_recorder.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/assistant_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';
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

  final sheet = find.byType(Material).first;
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
      preferences: MemoryAssistantPreferencesRepository(readingAloud),
      isPaired: () => true,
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
    await tester.pump(const Duration(milliseconds: 500));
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
      timestamp: stack.clock.now(),
    ),
  );

  Future<void> ask(WidgetTester tester, String question) async {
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
    interrupt: false,
  );

  group('The orb seat', () {
    testWidgets('should be reported in physical pixels', (tester) async {
      tester.view
        ..devicePixelRatio = 2.5
        ..physicalSize = const Size(390 * 2.5, 844 * 2.5)
        ..viewPadding = const FakeViewPadding(bottom: 24 * 2.5);
      await open(tester);
      final seat = tester.getRect(find.bySemanticsLabel('Send now'));
      final orb = platform.renders.last.orb!;
      expect(orb.centerX, 195 * 2.5);
      expect(orb.centerY, closeTo(seat.center.dy * 2.5, 0.01));
      expect(orb.diameter, seat.width * 2.5);
      expect(platform.renders.last.dark, isTrue);
    });

    testWidgets('should be reported again when the sheet is dragged', (
      tester,
    ) async {
      await open(tester);
      final before = platform.renders.last.orb!;
      final drag = await tester.startGesture(
        tester.getCenter(find.text('Listening')),
      );
      await drag.moveBy(const Offset(0, 30));
      await drag.moveBy(const Offset(0, 40));
      await tester.pump();
      final seat = tester.getCenter(find.bySemanticsLabel('Send now'));
      expect(seat.dy, greaterThan(before.centerY + 30));
      expect(platform.renders.last.orb!.centerY, closeTo(seat.dy, 0.01));
      await drag.up();
      await settle(tester);
    });

    testWidgets('should be hidden while another page covers the sheet', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.text('New chat'));
      await settle(tester);
      expect(find.text('Chats'), findsOneWidget);
      expect(platform.renders.last.orb, isNull);
      await tester.tap(find.byTooltip('Close picker'));
      await settle(tester);
      expect(platform.renders.last.orb, isNotNull);
    });

    testWidgets('should act like a tap on the orb for screen readers', (
      tester,
    ) async {
      Future<void> activate(String label) async {
        tester.semantics.tap(find.semantics.byLabel(label));
        await settle(tester);
      }

      await open(tester);
      await activate('Send now');
      expect(input.finishes, 1);
      await ask(tester, 'Which stop?');
      expect(find.text('Tap to stop'), findsOneWidget);
      await activate('Stop');
      expect(stack.gatewayClient.stopRequests, ['conv-1']);
      await turn(tester, ChatTurnStatus.stopped);
      expect(find.text('Tap to talk'), findsOneWidget);
      await activate('Talk');
      expect(input.isListening, isTrue);
      await ask(tester, 'Again?');
      await answer(tester, 'Portas do Sol');
      expect(find.text('Tap to interrupt'), findsOneWidget);
      await activate('Interrupt');
      expect(output.isSpeaking, isFalse);
      expect(find.text('Listening'), findsOneWidget);
    });
  });

  group('The hint while a reply is read', () {
    testWidgets('should offer talking only while Apollo listens', (
      tester,
    ) async {
      input.currentStatus = (
        recognition: SpeechRecognition.ready,
        language: 'English (United States)',
        interrupt: true,
      );
      await open(tester);
      await ask(tester, 'Which stop?');
      await answer(tester, 'Portas do Sol');
      expect(find.text('Talk or tap to interrupt'), findsOneWidget);

      await hear(tester, const ListenFailed(ListenFailure.failed));
      expect(find.text('Tap to interrupt'), findsOneWidget);
    });
  });

  group('The conversation', () {
    testWidgets('should show words live and then as a message', (tester) async {
      await open(tester);
      await hear(tester, const HeardPartial('Which stop has'));
      expect(find.textContaining('Which stop has'), findsOneWidget);
      expect(find.text('New chat'), findsOneWidget);
      await ask(tester, 'Which stop has the river view?');
      expect(
        inThread(find.text('Which stop has the river view?')),
        findsOneWidget,
      );
      expect(find.text('New chat'), findsNothing);
      await answer(tester, 'Get off at **Portas do Sol**.');
      expect(inThread(find.textContaining('Portas do Sol')), findsOneWidget);
    });

    testWidgets('should grow with the replies and then scroll', (tester) async {
      await open(tester);
      final empty = tester.getSize(sheet).height;
      await ask(tester, 'Which stop?');
      await answer(tester, 'Portas do Sol');
      final short = tester.getSize(sheet).height;
      expect(short, greaterThan(empty - 70));
      await message(
        tester,
        ChatMessageRole.assistant,
        List.filled(80, 'The terrace looks out over the river.').join('\n\n'),
      );
      final long = tester.getRect(sheet);
      expect(long.height, greaterThan(short));
      expect((long.top, long.bottom), (8, 836));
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
      await tester.tap(find.byTooltip('Type instead'));
      await settle(tester);
      await tester.enterText(composer, 'Thanks');
      await tester.pump();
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
      expect(find.text('Tap to talk'), findsOneWidget);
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
      expect(platform.renders.last.orb, isNull);
      expect(tester.getRect(sheet).bottom, 844 - 336 - 8);
      await tester.tap(find.byTooltip('Send answer'));
      await settle(tester);
      expect(stack.gatewayClient.promptResponses.single.text, 'Lisboa');
    });

    testWidgets('should be switched from the title', (tester) async {
      await open(tester);
      await ask(tester, 'Which stop?');
      await open(tester);
      expect(assistant.chat.activeConversationId, isNull);
      await tester.tap(find.text('New chat'));
      await settle(tester);
      await tester.tap(find.text('Which stop?'));
      await settle(tester);
      expect(assistant.chat.activeConversationId, 'conv-1');
      expect(find.text('Tap to stop'), findsOneWidget);
    });

    testWidgets('should open in the app', (tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('Open in Apollo'));
      expect(appOpenings, 1);
    });
  });

  group('Typing', () {
    testWidgets('should line up the text with the buttons beside it', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.byTooltip('Type instead'));
      await settle(tester);
      double middle(Finder finder) => tester.getCenter(finder).dy;
      expect(middle(composer), middle(find.byTooltip('Talk')));

      await tester.enterText(composer, 'Which stop?');
      await settle(tester);
      expect(middle(composer), middle(find.byTooltip('Talk')));
      expect(middle(composer), middle(find.byTooltip('Send message')));
    });

    testWidgets('should stay above the keyboard and send', (tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('Type instead'));
      await settle(tester);
      expect(input.isListening, isFalse);
      expect(platform.renders.last.orb, isNull);
      expect(tester.testTextInput.hasAnyClients, isTrue);
      tester.view.viewInsets = const FakeViewPadding(bottom: 336);
      await settle(tester);
      expect(tester.getRect(sheet).bottom, 844 - 336 - 8);
      await tester.enterText(composer, 'Did my salary arrive?');
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await settle(tester);
      expect(
        stack.gatewayClient.sentMessages.single.text,
        'Did my salary arrive?',
      );
      expect(composer, findsOneWidget);
    });

    testWidgets('should keep the draft while talking instead', (tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('Type instead'));
      await settle(tester);
      await tester.enterText(composer, 'Half a thought');
      await tester.pump();
      await tester.tap(find.byTooltip('Talk'));
      await settle(tester);
      expect(input.isListening, isTrue);
      expect(composer, findsNothing);
      await ask(tester, 'Which stop?');
      await tester.tap(find.byTooltip('Type instead'));
      await settle(tester);
      expect(find.text('Half a thought'), findsOneWidget);
    });
  });

  group('Voice messages', () {
    testWidgets('should count the time and send', (tester) async {
      speechIsUnavailable();
      await open(tester);
      expect(platform.renders.last.orb, isNull);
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
      await tester.tap(find.byTooltip('Cancel voice message'));
      await settle(tester);
      expect(recorder.discarded, 1);
      expect(find.text('Tap to talk'), findsOneWidget);
      expect(stack.gatewayClient.sentMessages, isEmpty);
    });
  });

  group('Problems', () {
    testWidgets('should offer the microphone and say when it stays blocked', (
      tester,
    ) async {
      platform.currentState = (
        supported: true,
        selected: true,
        screenAccess: true,
        microphone: false,
        open: true,
      );
      speechIsUnavailable();
      recorder.access = MicrophoneAccess.denied;
      await open(tester);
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
        supported: true,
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
      await hear(tester, const ListenFailed(ListenFailure.language));
      await tester.tap(find.text('Download'));
      await settle(tester);
      expect(input.downloads, 1);
      expect(find.text('Listening'), findsOneWidget);
    });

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
      'the button': (tester) => tester.tap(find.byTooltip('Close')),
      'a tap outside': (tester) => tester.tapAt(const Offset(195, 100)),
      'the back button': (tester) => tester.binding.handlePopRoute(),
      'a drag down': (tester) =>
          tester.drag(find.text('Listening'), const Offset(0, 180)),
      'a fling down': (tester) =>
          tester.fling(find.text('Listening'), const Offset(0, 60), 1500),
    };
    for (final MapEntry(key: name, value: close) in ways.entries) {
      testWidgets('should follow $name', (tester) async {
        await open(tester);
        await close(tester);
        await settle(tester);
        expect(platform.closes, 1);
      });
    }

    testWidgets('should not follow a short drag', (tester) async {
      await open(tester);
      final before = tester.getRect(sheet);
      await tester.timedDrag(
        find.text('Listening'),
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
      await tester.pump();
      expect(tester.getRect(sheet).bottom, 836);
      await settle(tester);
    });

    testWidgets('should reach almost to the edges of an unfolded phone', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(884, 1104);
      await open(tester);
      final rect = tester.getRect(sheet);
      expect((rect.left, rect.right), (8, 876));
    });

    testWidgets('should fit a narrow phone with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final word = 'Donaudampfschifffahrtsgesellschaftskapitän' * 4;
      await open(tester);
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
      expect((rect.left, rect.right), (8, 312));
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
      assistant.startTyping();
      tester.view.viewInsets = const FakeViewPadding(bottom: 253);
      await settle(tester);
      speechIsUnavailable();
      tester.view.resetViewInsets();
      unawaited(assistant.talk());
      await settle(tester);
      expect(find.byTooltip('Send voice message'), findsOneWidget);
      assistant.stopTalking();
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
        expect(tester.getRect(sheet).bottom, 836);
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

    final stops = List.filled(4, 'Get off at Portas do Sol.').join('\n\n');

    testWidgets('should rise softly with a reply while the orb stays still', (
      tester,
    ) async {
      await open(tester);
      await ask(tester, 'Which stop?');
      final before = tester.getRect(sheet).top;
      final orb = platform.renders.last.orb;

      receive(stops);
      await deliver(tester);
      expect(tester.getRect(sheet).top, closeTo(before, 1));
      final question = tester.getTopLeft(inThread(find.text('Which stop?')));
      final heights = await tops(tester);

      expect(heights.last, lessThan(before - 60));
      expectSoft([before, ...heights], maxStep: 25);
      final moved = tester.getTopLeft(inThread(find.text('Which stop?')));
      expect(moved.dy - question.dy, closeTo(heights.last - before, 1));
      expect(platform.renders.last.orb, orb);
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
      await hear(tester, const HeardPartial('Which stop?'));
      final before = tester.getRect(sheet).top;
      final orb = platform.renders.last.orb;

      input.emit(const Heard('Which stop?'));
      await deliver(tester);
      final heights = [before, ...await tops(tester)];

      expect(assistant.chat.activeConversationId, isNotNull);
      expectSoft(heights, maxStep: 8);
      expect(platform.renders.last.orb, orb);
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
      final heights = await tops(tester);

      expect(heights.last, greaterThan(before + 60));
      expectSoft([before, ...heights], maxStep: 35);
    });

    testWidgets('should reach the status bar with a long chat', (tester) async {
      tester.view.viewPadding = const FakeViewPadding(top: 40);
      await open(tester);
      await ask(tester, 'Which stop?');
      await answer(tester, List.filled(12, stops).join('\n\n'));
      expect(tester.getRect(sheet).top, 48);
    });

    testWidgets('should stay above a rising keyboard', (tester) async {
      await open(tester);
      await ask(tester, 'Which stop?');
      await answer(tester, List.filled(12, stops).join('\n\n'));
      await tester.tap(find.byTooltip('Type instead'));
      for (var inset = 0.0; inset <= 320; inset += 20) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        await tester.pump(frame);
        final rect = tester.getRect(sheet);
        expect(rect.bottom, 836 - inset);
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
