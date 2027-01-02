import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_row_circle.dart';
import 'package:apollo/assistant/presentation/assistant_sheet.dart';
import 'package:apollo/assistant/presentation/living_bubble.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/chat_connection_banner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/assistant_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/live_fakes.dart';

void main() {
  late TestChatStack stack;
  late FakeAssistantPlatform platform;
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
  final send = find.byTooltip('Send message');

  setUp(usePhoneSize);
  setUp(() async {
    stack = await TestChatStack.open();
    platform = FakeAssistantPlatform();
    appOpenings = 0;
    lastMessageId = 0;
    assistant = await buildTestAssistant(stack, platform);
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
    ),
  );

  Future<void> ask(WidgetTester tester, String question) async {
    await tester.enterText(composer, question);
    await settle(tester);
    await tester.tap(send);
    await settle(tester);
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
        promptId: 'prompt:1',
        conversationId: 'conv-1',
        timestamp: stack.clock.now(),
        content: approval ?? question!,
      ),
    ),
  );

  /// The events of the assistant come from outside the test's fake time.
  Future<void> waitInVainForKeyboard(WidgetTester tester) => tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 260)),
  );

  group('The bubble after the power button', () {
    Future<void> lookAtEarlierChat(WidgetTester tester) async {
      await open(tester);
      await ask(tester, 'Which stop?');
      await answer(tester, 'Portas do Sol');
      platform.emit(const AssistantClosed());
      await settle(tester);
      await open(tester);
      await waitInVainForKeyboard(tester);
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('assistant-row-conv-1')));
      await settle(tester);
    }

    testWidgets('should stay once Hermes got an answer', (tester) async {
      await lookAtEarlierChat(tester);
      await prompt(
        tester,
        question: ChatQuestionPrompt(
          question: 'Which way?',
          choices: const [ChatPromptChoice(label: 'Downhill')],
        ),
      );
      expect(platform.renders.last.keepsBubble, isFalse);

      await tester.tap(find.text('Downhill'));
      await settle(tester);

      expect(platform.renders.last.keepsBubble, isTrue);
    });

    testWidgets('should stay once a failed turn is tried again', (
      tester,
    ) async {
      await lookAtEarlierChat(tester);
      await turn(tester, ChatTurnStatus.started);
      await turn(tester, ChatTurnStatus.failed);
      expect(platform.renders.last.keepsBubble, isFalse);

      await tester.tap(find.text('Try again'));
      await settle(tester);

      expect(platform.renders.last.keepsBubble, isTrue);
    });
  });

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

  group('The bubble of a closing sheet', () {
    const held = (centerX: 300.0, centerY: 400.0, diameter: 60.0);
    final picture = find.byWidgetPredicate(
      (widget) => widget is LivingBubble && widget.texture != null,
    );

    void raiseKeyboard(WidgetTester tester, double height) =>
        tester.view.viewInsets = FakeViewPadding(bottom: height);

    /// The events of the assistant come from outside the test's fake time.
    Future<void> showFrame(WidgetTester tester) async {
      await tester.pump();
      await tester.runAsync(pumpEventQueue);
    }

    testWidgets('should stay where Android draws it while the sheet follows '
        'the keyboard', (tester) async {
      raiseKeyboard(tester, 300);
      await open(tester);
      final sheetBefore = tester.getCenter(bubble);
      platform.emit(const AssistantLeaving(held));

      raiseKeyboard(tester, 200);
      await tester.pump();

      expect(tester.getCenter(bubble).dy, sheetBefore.dy + 100);
      expect(
        tester.getRect(picture),
        Rect.fromCircle(center: const Offset(300, 400), radius: 30),
      );
      await settle(tester);
    });

    testWidgets('should only be given back once Flutter has drawn the sheet '
        'without it', (tester) async {
      await open(tester);
      platform.emit(const AssistantLeaving(held));

      await showFrame(tester);
      expect(picture, findsOneWidget);
      await showFrame(tester);
      expect(picture, findsNothing);
      await showFrame(tester);
      expect(platform.givebacks, 0);
      await showFrame(tester);
      expect(platform.givebacks, 1);
    });

    testWidgets('should return to its seat when the assistant opens again', (
      tester,
    ) async {
      await open(tester);
      platform.emit(const AssistantLeaving(held));
      await tester.pump();

      platform.emit(const AssistantOpened(resume: true));
      await settle(tester);

      expect(
        tester.getCenter(picture),
        offsetMoreOrLessEquals(tester.getCenter(bubble)),
      );
      expect(platform.givebacks, 0);
    });

    testWidgets('should bring the sheet back up when the assistant opens '
        'again after a drag', (tester) async {
      await open(tester);
      final before = tester.getCenter(bubble);
      await tester.drag(find.byType(TextField), const Offset(0, 180));
      platform.emit(const AssistantLeaving(held));
      await tester.pump(const Duration(milliseconds: 50));

      platform.emit(const AssistantOpened(resume: true));
      await settle(tester);

      expect(tester.getCenter(bubble), offsetMoreOrLessEquals(before));
    });
  });

  group('The flight of the bubble', () {
    Future<void> openFromTheEdge(WidgetTester tester) {
      tester.view
        ..devicePixelRatio = 2.5
        ..physicalSize = const Size(390 * 2.5, 844 * 2.5);
      platform.entrance = (
        bubble: 7,
        from: (centerX: 900, centerY: 750, diameter: 160),
      );
      return open(tester);
    }

    testWidgets('should be reported in physical pixels from the edge of the '
        'screen until it lands', (tester) async {
      await openFromTheEdge(tester);

      final start = platform.flight.first;
      expect(start.centerX, closeTo(900, 0.01));
      expect(start.centerY, closeTo(750, 0.01));
      expect(start.diameter, closeTo(160, 0.01));
      final seat = tester.getCenter(bubble) * 2.5;
      final end = platform.flight.last;
      expect(end.centerX, closeTo(seat.dx, 0.01));
      expect(end.centerY, closeTo(seat.dy, 0.01));
      expect(end.diameter, closeTo(52 * 2.5, 0.01));
      expect(platform.landings, 1);
    });

    testWidgets('should be reported up to its end when frames are dropped', (
      tester,
    ) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(390, 844);
      platform
        ..entrance = (
          bubble: 7,
          from: (centerX: 360, centerY: 300, diameter: 64),
        )
        ..emit(const AssistantOpened(resume: true));
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.dark(),
          home: AssistantSheet(controller: assistant, onOpenApp: () {}),
        ),
      );
      await tester.pump();
      await tester.pump();

      await tester.pump(const Duration(seconds: 1));

      final seat = tester.getCenter(bubble);
      final end = platform.flight.last;
      expect(end.centerX, closeTo(seat.dx, 0.01));
      expect(end.centerY, closeTo(seat.dy, 0.01));
      await settle(tester);
    });

    testWidgets('should not be reported when the bubble was not on the '
        'screen', (tester) async {
      platform.entrance = (bubble: 7, from: null);

      await open(tester);

      expect(platform.flight, isEmpty);
    });

    testWidgets('should not be reported when the sheet moves later', (
      tester,
    ) async {
      await openFromTheEdge(tester);
      platform.flight.clear();
      final before = tester.getCenter(bubble);

      final drag = await tester.startGesture(
        tester.getCenter(find.text('Ask Apollo')),
      );
      await drag.moveBy(const Offset(0, 30));
      await drag.moveBy(const Offset(0, 40));
      await tester.pump();
      final during = tester.getCenter(bubble);
      await drag.up();
      await settle(tester);

      expect(during.dy, greaterThan(before.dy));
      expect(platform.flight, isEmpty);
    });

    testWidgets('should not be reported with animations off', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );

      await openFromTheEdge(tester);

      expect(platform.flight, isEmpty);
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

    testWidgets('should stop the work of Hermes', (tester) async {
      await open(tester);
      await ask(tester, 'Which stop?');
      await tester.tap(find.byTooltip('Stop response'));
      await settle(tester);
      expect(stack.gatewayClient.stopRequests, ['conv-1']);
    });
  });

  group('The conversation', () {
    testWidgets('should show the question and the reply', (tester) async {
      await open(tester);
      await ask(tester, 'Which stop has the river view?');
      expect(
        inThread(find.text('Which stop has the river view?')),
        findsOneWidget,
      );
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
      await tester.tap(send);
      await settle(tester);
      expect(position.pixels, 0);
    });

    testWidgets('should run a command approved in the sheet', (tester) async {
      await open(tester);
      await ask(tester, 'Clean up');
      await prompt(
        tester,
        approval: ChatApprovalPrompt(
          command: 'rm -rf build',
          actions: const [
            ChatPromptAction(
              choice: 'once',
              label: 'Run once',
              style: ChatPromptActionStyle.primary,
            ),
          ],
        ),
      );
      await tester.tap(find.text('Run once'));
      await settle(tester);
      expect(
        stack.gatewayClient.promptResponses.single.response,
        const ChatApprovalDecisionResponse(choice: 'once', label: 'Run once'),
      );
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
      expect(
        stack.gatewayClient.promptResponses.single.response,
        const ChatFreeTextResponse('Lisboa'),
      );
    });

    testWidgets('should open in the app', (tester) async {
      await open(tester);
      await ask(tester, 'Which stop?');
      await tester.tap(find.byTooltip('Open in Apollo'));
      expect(appOpenings, 1);
    });
  });

  group('Typing', () {
    testWidgets('should line up the text with the button beside it', (
      tester,
    ) async {
      await open(tester);
      double middle(Finder finder) => tester.getCenter(finder).dy;

      await tester.enterText(composer, 'Which stop?');
      await settle(tester);
      expect(middle(composer), middle(send));
    });

    testWidgets('should stay above the keyboard and send', (tester) async {
      await open(tester);
      tester.view.viewInsets = const FakeViewPadding(bottom: 336);
      await settle(tester);
      expect(tester.getRect(sheet).bottom, 844 - 336);
      await tester.enterText(composer, 'Did my salary arrive?');
      await settle(tester);
      await tester.tap(send);
      await settle(tester);
      expect(
        stack.gatewayClient.sentMessages.single.text,
        'Did my salary arrive?',
      );
      expect(composer, findsOneWidget);
    });
  });

  group('Problems', () {
    testWidgets('should offer screen access after Hermes tried to look', (
      tester,
    ) async {
      platform.currentState = (
        selected: true,
        screenAccess: false,
        microphone: true,
      );
      await open(tester);
      await ask(tester, 'What is this?');
      await hermes(
        tester,
        const ChatStepEvent(
          conversationId: 'conv-1',
          step: ActivityStep(
            stepId: 'look',
            kind: ActivityStepKind.tool,
            status: ActivityStepStatus.completed,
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

    testWidgets('should show that it tries again, however fast that fails', (
      tester,
    ) async {
      stack.gatewayClient
        ..connectError = const ChatGatewayUnavailableException('Offline')
        ..emitConnectionState(ChatGatewayConnectionState.disconnected);
      await open(tester);
      await tester.pump(const Duration(seconds: 5));
      await settle(tester);

      await tester.tap(find.text('Try again'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Connecting…'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);

      await tester.pump(const Duration(milliseconds: 600));
      await settle(tester);
      expect(find.text('Hermes is out of reach'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('should show that it tries again for as long as it does', (
      tester,
    ) async {
      stack.gatewayClient
        ..connectError = const ChatGatewayUnavailableException('Offline')
        ..emitConnectionState(ChatGatewayConnectionState.disconnected);
      await open(tester);
      await tester.pump(const Duration(seconds: 5));
      await settle(tester);
      final connecting = stack.gatewayClient.pendingConnect = Completer<void>();

      await tester.tap(find.text('Try again'));
      await settleLiveStreams(tester, settleAnimations: false);
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Connecting…'), findsOneWidget);
      expect(find.text('Hermes is out of reach'), findsNothing);

      connecting.complete();
      await settle(tester);
      expect(find.text('Hermes is out of reach'), findsOneWidget);
    });
  });

  group('Closing', () {
    final ways = <String, Future<void> Function(WidgetTester)>{
      'a tap outside': (tester) => tester.tapAt(const Offset(195, 100)),
      'the back button': (tester) => tester.binding.handlePopRoute(),
      'a drag down': (tester) =>
          tester.drag(find.byType(TextField), const Offset(0, 180)),
      'a fling down': (tester) =>
          tester.fling(find.byType(TextField), const Offset(0, 60), 1500),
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

      await tester.tap(find.bySemanticsLabel('New chat').first);
      await settle(tester);
      expect(platform.closes, 1);
      await tester.tap(find.bySemanticsLabel('New chat').first);
      expect(platform.closes, 2);
    });

    testWidgets('should leave no bubble when it is dropped on the X', (
      tester,
    ) async {
      await open(tester);
      final drag = await tester.startGesture(tester.getCenter(bubble));
      await drag.moveBy(const Offset(0, 30));
      await tester.pump();
      final target = find.byKey(const ValueKey('assistant-row-remove'));
      await drag.moveTo(tester.getCenter(target));
      await settle(tester);

      await drag.up();
      await settle(tester);

      expect((platform.dismissals, platform.closes), (1, 0));
    });

    group('from the row of chats', () {
      Finder circle(String id) => find.byKey(ValueKey('assistant-row-$id'));
      const between = Offset(AssistantRowCircle.size / 2 + 4.5, 0);

      Future<void> openChats(WidgetTester tester, int count) async {
        final ids = [for (var i = 0; i < count; i++) 'chat-$i'];
        await tester.runAsync(() async {
          for (final id in ids) {
            await stack.db.saveConversation(
              Conversation(id: id, title: id, updatedAt: stack.clock.now()),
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

        await tester.tapAt(tester.getCenter(bubble) - const Offset(80, 0));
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
        find.byType(TextField),
        const Offset(0, 40),
        const Duration(seconds: 1),
      );
      await settle(tester);
      expect(platform.closes, 0);
      expect(tester.getRect(sheet), before);
    });
  });

  group('The layout', () {
    testWidgets('should come in by itself where no bubble is handed over', (
      tester,
    ) async {
      platform.handsBubbleOver = false;
      await open(tester);

      expect(tester.getRect(sheet).bottom, 844);
      expect(find.byType(Texture), findsNothing);
      expect(platform.takeovers, 0);
      expect(platform.flight, isEmpty);
      expect(tester.widget<TextField>(composer).focusNode!.hasFocus, isTrue);
    });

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

    testWidgets('should float above the navigation bar of an unfolded device', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(884, 1104)
        ..viewPadding = const FakeViewPadding(bottom: 24);
      await open(tester);
      final rect = tester.getRect(sheet);
      expect((rect.left, rect.right, rect.bottom), (8, 876, 1104 - 24 - 8));
      expect(platform.renders.last.reachesBottomEdge, isFalse);
    });

    testWidgets('should fill the edges of a compact screen and keep the text '
        'field above the navigation bar', (tester) async {
      tester.view.viewPadding = const FakeViewPadding(bottom: 48);
      await open(tester);
      final rect = tester.getRect(sheet);
      expect((rect.left, rect.right, rect.bottom), (0, 390, 844));
      expect(
        tester.getRect(find.byType(ChatComposer)).bottom,
        lessThanOrEqualTo(844 - 48),
      );
      expect(platform.renders.last.reachesBottomEdge, isTrue);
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

    testWidgets('should fit a phone on its side above the keyboard', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(923, 411)
        ..viewPadding = const FakeViewPadding(top: 52, bottom: 24)
        ..viewInsets = const FakeViewPadding(bottom: 252);

      await open(tester);

      final rect = tester.getRect(sheet);
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(tester.getRect(find.byType(ChatComposer)).top, greaterThan(50));
      expect(find.text('Live').hitTestable(), findsOne);
    });

    testWidgets('should follow a device that is unfolded and folded again', (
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

    testWidgets('should fit a narrow screen with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final word = 'Donaudampfschifffahrtsgesellschaftskapitän' * 4;
      await open(tester);
      await tester.enterText(composer, List.filled(20, word).join(' '));
      await settle(tester);
      await ask(tester, word);
      await answer(tester, word);
      await prompt(
        tester,
        approval: ChatApprovalPrompt(command: word, actions: const []),
      );
      final rect = tester.getRect(sheet);
      expect((rect.left, rect.right), (0, 320));
      await hermes(tester, const ChatPromptClosedEvent('prompt:1'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 253);
      await settle(tester);
      expect(tester.getRect(sheet).bottom, 568 - 253);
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
      await tester.enterText(composer, 'Which stop?');
      await settle(tester);
      final before = tester.getRect(sheet).top;

      await tester.tap(send);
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

      assistant.startNewChat();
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

    group('for a chat from the list', () {
      IncomingChatMessage tripMessage(int id, String text) =>
          IncomingChatMessage(
            conversationId: 'trip',
            serverMessageId: id,
            role: ChatMessageRole.assistant,
            content: text,
            createdAt: stack.clock.now(),
          );

      Future<void> openList(WidgetTester tester) async {
        await tester.runAsync(() async {
          for (var i = 0; i < 20; i++) {
            await stack.messages.upsert(
              IncomingChatMessage(
                conversationId: 'chat-$i',
                serverMessageId: 1000 + i,
                role: ChatMessageRole.assistant,
                content: 'Soup',
                createdAt: stack.clock.now(),
              ),
            );
          }
        });
        await open(tester);
        assistant.showPlace(AssistantPlace.allChats);
        await settle(tester);
      }

      /// Opens the chat, then lets Hermes answer with [messages], or fail
      /// without them.
      Future<({List<double> waiting, List<double> answered})> openTrip(
        WidgetTester tester, {
        required List<IncomingChatMessage>? messages,
      }) async {
        final answer = Completer<ChatHistoryPage>();
        stack.gatewayClient.onFetchHistory = (_) => answer.future;
        assistant.openConversation('trip');
        await deliver(tester);
        final waiting = await tops(tester);
        if (messages == null) {
          answer.completeError(
            const ChatGatewayUnavailableException('No answer'),
          );
        } else {
          answer.complete(
            ChatHistoryPage(
              messages: messages,
              hasMore: false,
              unchanged: false,
            ),
          );
        }
        await tester.runAsync(pumpEventQueue);
        await deliver(tester);
        return (waiting: waiting, answered: await tops(tester));
      }

      final progress = find.descendant(
        of: find.byType(AssistantSheet),
        matching: find.byType(CircularProgressIndicator),
      );

      testWidgets('should stay while Hermes sends a long one', (tester) async {
        await openList(tester);
        final before = tester.getRect(sheet).top;

        final (:waiting, :answered) = await openTrip(
          tester,
          messages: [for (var i = 1; i <= 12; i++) tripMessage(i, stops)],
        );

        expect([...waiting, ...answered], everyElement(before));
        expect(inThread(find.textContaining('Portas do Sol')), findsWidgets);
        await settle(tester);
      });

      testWidgets('should stay while Hermes completes a long one', (
        tester,
      ) async {
        await tester.runAsync(
          () => stack.messages.upsert(tripMessage(12, 'Enjoy the view')),
        );
        await openList(tester);
        final before = tester.getRect(sheet).top;

        final (:waiting, :answered) = await openTrip(
          tester,
          messages: [
            for (var i = 1; i < 12; i++) tripMessage(i, stops),
            tripMessage(12, 'Enjoy the view'),
          ],
        );

        expect([...waiting, ...answered], everyElement(before));
        await settle(tester);
      });

      testWidgets('should shrink once when Hermes sends a short one', (
        tester,
      ) async {
        await openList(tester);
        final before = tester.getRect(sheet).top;

        final (:waiting, :answered) = await openTrip(
          tester,
          messages: [tripMessage(1, 'Soup')],
        );

        expect(waiting, everyElement(before));
        expect(answered.last, greaterThan(before + 60));
        expectSoft([before, ...answered], maxStep: 250);
        await settle(tester);
      });

      testWidgets('should show progress until Hermes answers', (tester) async {
        await openList(tester);
        final answer = Completer<ChatHistoryPage>();
        stack.gatewayClient.onFetchHistory = (_) => answer.future;
        assistant.openConversation('trip');
        await deliver(tester);
        await tops(tester, frames: 10);
        expect(progress, findsOneWidget);

        answer.completeError(
          const ChatGatewayUnavailableException('No answer'),
        );
        await settle(tester);
        expect(progress, findsNothing);
      });

      testWidgets('should shrink when Hermes does not answer', (tester) async {
        await openList(tester);
        final before = tester.getRect(sheet).top;

        final (:waiting, :answered) = await openTrip(tester, messages: null);

        expect(waiting, everyElement(before));
        expect(answered.last, greaterThan(before + 60));
        await settle(tester);
      });

      testWidgets('should not wait without a connection', (tester) async {
        await openList(tester);
        final before = tester.getRect(sheet).top;
        stack.gatewayClient.emitConnectionState(
          ChatGatewayConnectionState.disconnected,
        );
        await settle(tester);

        assistant.openConversation('trip');
        await deliver(tester);
        final heights = await tops(tester);

        expect(heights.last, greaterThan(before + 60));
        expect(progress, findsNothing);
        await settle(tester);
      });

      testWidgets('should only rise from a new chat to a long one', (
        tester,
      ) async {
        await open(tester);
        final before = tester.getRect(sheet).top;

        final (:waiting, :answered) = await openTrip(
          tester,
          messages: [for (var i = 1; i <= 12; i++) tripMessage(i, stops)],
        );

        expect(waiting.last, lessThan(before - 20));
        expect(answered.last, lessThan(waiting.last - 60));
        expectSoft([before, ...waiting, ...answered], maxStep: 300);
        await settle(tester);
      });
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
