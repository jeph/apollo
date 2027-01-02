import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_sheet.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/chat_shell.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/notifications/presentation/in_app_banner.dart';
import 'package:apollo/overlay/data/android_bubbles.dart';
import 'package:apollo/overlay/presentation/bubble_controller.dart';
import 'package:apollo/settings/presentation/settings_screen.dart';
import 'package:apollo/shared/keyboard.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/android_control_fakes.dart';
import '../../support/appearance_fakes.dart';
import '../../support/assistant_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/live_fakes.dart';
import '../../support/pairing_fakes.dart';

void main() {
  const channel = MethodChannel('apollo/bubbles');
  const answered = 'Get off at Portas do Sol.';
  late TestChatStack stack;
  late FakeAssistantPlatform platform;
  late AssistantController assistant;
  late MemoryAssistantBubbleRepository edge;
  late FakeAndroidControl androidControl;
  late BubbleController bubbles;
  late bool expanded;
  late ValueNotifier<bool> keyboard;

  final sheet = find.byType(AssistantSheet);
  final input = find.byKey(const ValueKey('chat-composer-input'));

  setUp(usePhoneSize);
  setUp(() async {
    expanded = false;
    keyboard = ValueNotifier(false);
    addTearDown(keyboard.dispose);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          return {'enabled': true, 'expanded': expanded};
        });
    stack = await TestChatStack.open();
    platform = FakeAssistantPlatform();
    edge = MemoryAssistantBubbleRepository();
    androidControl = FakeAndroidControl();
    bubbles = BubbleController(const AndroidBubbles(channel));
    await bubbles.initialize();
    assistant = await buildTestAssistant(
      stack,
      platform,
      androidControl: androidControl,
      androidControlPreferences: MemoryAndroidControlPreferencesRepository(
        enabled: true,
      ),
    );
    addTearDown(() async {
      assistant.dispose();
      bubbles.dispose();
      await pumpEventQueue();
    });
    await assistant.initialize();
  });

  Future<void> settle(WidgetTester tester) async {
    await settleLiveStreams(tester, settleAnimations: false);
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> launch(WidgetTester tester, {bool androidBubbles = true}) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final appearance = AppearanceController(
      repository: MemoryAppearanceRepository(),
    );
    addTearDown(appearance.dispose);
    final liveSettings = await memoryLiveSettings();
    final autoDismiss = await memoryAutoDismiss();
    await tester.pumpWidget(
      MaterialApp(
        theme: ApolloTheme.dark(),
        home: PhysicalKeyboardScope(
          connected: keyboard,
          child: ChatShell(
            appearanceController: appearance,
            chatController: stack.controller,
            gateway: buildTestPairedGateway(),
            onCheckConnection: () {},
            onPairDifferentGateway: () {},
            onUnpair: () {},
            bubbles: androidBubbles ? bubbles : null,
            assistant: (
              platform: platform,
              preferences: MemoryAssistantPreferencesRepository(),
              bubble: edge,
              autoDismiss: autoDismiss,
              desktop: null,
              live: liveSettings,
              androidControl: (
                platform: FakeAndroidControl(),
                preferences: MemoryAndroidControlPreferencesRepository(),
              ),
            ),
            assistantController: assistant,
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> emit(WidgetTester tester, AssistantEvent event) async {
    platform.emit(event);
    await settle(tester);
  }

  Future<void> openSheet(WidgetTester tester, {bool resume = false}) =>
      emit(tester, AssistantOpened(resume: resume));

  Future<void> closeSheet(WidgetTester tester) =>
      emit(tester, const AssistantClosed());

  Future<void> bubble(WidgetTester tester, String method, Object? value) async {
    if (method == 'visibility') expanded = value == true;
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall(method, value)),
      null,
    );
    await settle(tester);
  }

  Future<void> reply(WidgetTester tester, String text) async {
    stack.gatewayClient.emitEvent(
      ChatIncomingMessageEvent(
        IncomingChatMessage(
          conversationId: 'trip',
          serverMessageId: 7,
          role: ChatMessageRole.assistant,
          content: text,
          createdAt: stack.clock.now(),
        ),
        eventId: 'reply-7',
      ),
    );
    await settle(tester);
  }

  Future<void> openTrip(WidgetTester tester) async {
    await openSheet(tester);
    await tester.runAsync(() async => assistant.openConversation('trip'));
    await settle(tester);
  }

  Future<void> askInTrip(WidgetTester tester) async {
    await openTrip(tester);
    await tester.runAsync(() => assistant.submit('Which stop?'));
    await settle(tester);
    final sent = stack.gatewayClient.sentMessages.last;
    stack.gatewayClient
      ..emitEvent(
        ChatIncomingMessageEvent(
          IncomingChatMessage(
            conversationId: 'trip',
            serverMessageId: 6,
            clientMessageId: sent.clientMessageId,
            role: ChatMessageRole.user,
            content: sent.text,
            createdAt: stack.clock.now(),
          ),
        ),
      )
      ..emitEvent(
        ChatTurnEvent(
          conversationId: 'trip',
          status: ChatTurnStatus.started,
          clientMessageId: sent.clientMessageId,
        ),
      );
    await settle(tester);
  }

  /// Sending a message starts work that has to end inside the test.
  Future<void> disconnect(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
  }

  void moveToBackground(WidgetTester tester) {
    addTearDown(
      () => tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed),
    );
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
  }

  group('The assistant over the app', () {
    testWidgets('should hide the app and give it back as it was', (
      tester,
    ) async {
      await launch(tester);
      await tester.enterText(input, 'Half a thought');

      await openSheet(tester);
      expect(sheet, findsOneWidget);
      expect(find.text('Half a thought'), findsNothing);

      await closeSheet(tester);
      expect(sheet, findsNothing);
      expect(find.text('Half a thought'), findsOneWidget);
    });

    testWidgets('should start each opening with a new sheet', (tester) async {
      await launch(tester);
      await openSheet(tester);
      final first = tester.state(sheet);
      await closeSheet(tester);

      await openSheet(tester, resume: true);

      expect(tester.state(sheet), isNot(first));
    });

    testWidgets('should be closed by back instead of the app changing page', (
      tester,
    ) async {
      stack.controller.openConversation('trip');
      await launch(tester);
      await openSheet(tester);

      await tester.binding.handlePopRoute();
      await settle(tester);

      expect(platform.closes, 1);
      expect(stack.controller.activeConversationId, 'trip');
    });

    testWidgets('should continue in the app with the chat and the draft', (
      tester,
    ) async {
      await launch(tester);
      await openTrip(tester);
      assistant.chat.page.draft = 'And the way back?';

      await tester.tap(find.byTooltip('Open in Apollo'));
      expect(platform.appOpenings, 1);
      await closeSheet(tester);

      expect(stack.controller.activeConversationId, 'trip');
      expect(stack.controller.page.draft, 'And the way back?');
      expect(assistant.chat.page.draft, isEmpty);
    });

    testWidgets('should continue in the app with the text and the files of a '
        'new chat', (tester) async {
      await launch(tester);
      await openSheet(tester);
      assistant.chat.page.fillDraft(
        'Is this the right tram?',
        attachments: [
          OutgoingAttachment(
            name: 'ticket.pdf',
            mimeType: 'application/pdf',
            bytes: Uint8List.fromList([1, 2, 3]),
          ),
        ],
      );
      await settle(tester);

      await tester.tap(find.byTooltip('Open in Apollo'));
      await settle(tester);
      await closeSheet(tester);

      expect(sheet, findsNothing);
      expect(find.text('Is this the right tram?'), findsOneWidget);
      expect(find.text('ticket.pdf'), findsOneWidget);
    });

    testWidgets('should continue in the app with all chats, also over the '
        'Inbox', (tester) async {
      stack.controller.openInbox();
      await launch(tester);
      await openSheet(tester);
      await tester.tap(find.bySemanticsLabel('All chats'));
      await settle(tester);

      await tester.tap(find.byTooltip('Open in Apollo'));
      await settle(tester);
      expect(platform.appOpenings, 1);
      await closeSheet(tester);

      expect(find.byType(ConversationsScreen).hitTestable(), findsOneWidget);
    });

    testWidgets('should not show the page it was opened over', (tester) async {
      await launch(tester);
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(MaterialPageRoute<void>(builder: (_) => const Placeholder()));
      await tester.pumpAndSettle();

      platform.emit(const AssistantOpened(resume: false));
      await tester.pump();

      expect(find.byType(Placeholder), findsNothing);
      expect(sheet, findsOne);
      await tester.pumpAndSettle();
    });
  });

  group('The assistant in the app', () {
    Future<MaterialPageRoute<void>> openOverPage(WidgetTester tester) async {
      stack.controller.openConversation('ferry');
      await launch(tester);
      final page = MaterialPageRoute<void>(builder: (_) => const Placeholder());
      tester.state<NavigatorState>(find.byType(Navigator)).push(page);
      await tester.pumpAndSettle();
      await emit(tester, const AssistantOpened(resume: false, isInApp: true));
      return page;
    }

    testWidgets('should open over the page that stays in sight', (
      tester,
    ) async {
      final page = await openOverPage(tester);
      expect(sheet, findsOne);
      expect(find.byType(Placeholder), findsOne);

      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(platform.closes, 1);
      await closeSheet(tester);

      expect(sheet, findsNothing);
      expect(page.isCurrent, isTrue);
      expect(stack.controller.activeConversationId, 'ferry');
    });

    testWidgets('should continue on the first page, without those above', (
      tester,
    ) async {
      final page = await openOverPage(tester);
      await tester.runAsync(() async => assistant.openConversation('trip'));
      await settle(tester);

      await tester.tap(find.byTooltip('Open in Apollo'));
      await settle(tester);
      await closeSheet(tester);

      expect(sheet, findsNothing);
      expect(page.isActive, isFalse);
      expect(stack.controller.activeConversationId, 'trip');
    });

    testWidgets('should close when Apollo goes to another page itself', (
      tester,
    ) async {
      await openOverPage(tester);

      tester
          .state<NavigatorState>(find.byType(Navigator))
          .popUntil((route) => route.isFirst);
      await settle(tester);
      await emit(
        tester,
        const AssistantLeaving((centerX: 300, centerY: 400, diameter: 50)),
      );

      expect(sheet, findsNothing);
      expect(platform.closes, 1);
    });

    testWidgets('should move over another app with the gesture there', (
      tester,
    ) async {
      final page = await openOverPage(tester);

      await openSheet(tester);

      expect(sheet, findsOne);
      expect(find.byType(Placeholder), findsNothing);
      expect(page.isActive, isFalse);
      expect(platform.closes, 0);
    });

    testWidgets('should open again while it still leaves', (tester) async {
      await openOverPage(tester);
      platform.emit(const AssistantClosed());
      await tester.pump(const Duration(milliseconds: 50));

      await emit(tester, const AssistantOpened(resume: true, isInApp: true));

      expect(sheet, findsOne);
      expect(assistant.isInApp, isTrue);
    });

    testWidgets('should be gone at once when it closes while Apollo leaves '
        'the screen', (tester) async {
      await openOverPage(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);

      platform.emit(const AssistantClosed());
      moveToBackground(tester);
      await tester.pump();

      expect(sheet, findsNothing);
    });

    testWidgets('should offer a screenshot only over other apps', (
      tester,
    ) async {
      Future<void> openMenu() async {
        await tester.tap(
          find.descendant(
            of: sheet,
            matching: find.byTooltip('Attach photos or files'),
          ),
        );
        await settle(tester);
      }

      await launch(tester);
      await emit(tester, const AssistantOpened(resume: false, isInApp: true));
      await openMenu();
      expect(find.text('Files'), findsOne);
      expect(find.text('Screenshot'), findsNothing);

      await openSheet(tester);
      await openMenu();
      expect(find.text('Screenshot'), findsOne);
    });

    testWidgets('should not show Apollo itself to Hermes', (tester) async {
      await launch(tester);
      await emit(tester, const AssistantOpened(resume: false, isInApp: true));
      await tester.runAsync(() async => assistant.openConversation('trip'));
      await settle(tester);
      await tester.runAsync(() => assistant.submit('Which stop?'));
      await settle(tester);

      expect(stack.gatewayClient.visibleConversations, {'trip'});
      expect(stack.gatewayClient.screenConversation, isNull);
      await disconnect(tester);
    });
  });

  group('The visible chat', () {
    testWidgets('should be the one in the sheet until it closes', (
      tester,
    ) async {
      stack.controller.openConversation('ferry');
      await launch(tester);
      expect(stack.gatewayClient.visibleConversations, {'ferry'});

      await openTrip(tester);
      expect(stack.gatewayClient.visibleConversations, {'trip'});
      expect(stack.gatewayClient.previews, isEmpty);
      expect(stack.gatewayClient.screenConversation, isNull);

      await closeSheet(tester);
      expect(stack.gatewayClient.visibleConversations, {'ferry'});
    });

    testWidgets('should not have to be the one Hermes may look for', (
      tester,
    ) async {
      await launch(tester);
      await askInTrip(tester);
      expect(stack.gatewayClient.screenConversation, 'trip');

      assistant.openConversation('ferry');
      await settle(tester);
      expect(stack.gatewayClient.visibleConversations, {'ferry'});
      expect(stack.gatewayClient.screenConversation, 'trip');

      await closeSheet(tester);
      expect(
        stack.gatewayClient.screenConversation,
        isNull,
        reason: 'Apollo itself is in front',
      );

      stack.gatewayClient.emitEvent(
        const ChatTurnEvent(
          conversationId: 'trip',
          status: ChatTurnStatus.finished,
        ),
      );
      await settle(tester);
      expect(assistant.screenConversationId, isNull);
      await disconnect(tester);
    });

    testWidgets('should be offered for control while the user allows it', (
      tester,
    ) async {
      await launch(tester);
      await askInTrip(tester);
      expect(stack.gatewayClient.canControlAndroid, isFalse);

      androidControl.change(enabled: true);
      await settle(tester);
      expect(stack.gatewayClient.screenConversation, 'trip');
      expect(stack.gatewayClient.canControlAndroid, isTrue);

      androidControl.change(enabled: false);
      await settle(tester);
      expect(stack.gatewayClient.screenConversation, 'trip');
      expect(stack.gatewayClient.canControlAndroid, isFalse);
      await disconnect(tester);
    });

    testWidgets('should not be the open chat while a list covers it', (
      tester,
    ) async {
      await launch(tester);
      await openTrip(tester);

      assistant.showPlace(AssistantPlace.allChats);
      await settle(tester);

      expect(stack.gatewayClient.visibleConversations, isEmpty);
    });

    testWidgets('should leave with the sheet that closes in the background', (
      tester,
    ) async {
      await launch(tester);
      await openSheet(tester);
      moveToBackground(tester);

      platform.emit(const AssistantClosed());
      await tester.pump();

      expect(sheet, findsNothing);
    });

    testWidgets('should not be the one in the app when the sheet opens over '
        'another app', (tester) async {
      stack.controller.openConversation('trip');
      await launch(tester);
      moveToBackground(tester);
      await reply(tester, answered);
      expect(stack.gatewayClient.visibleConversations, isEmpty);

      platform.emit(const AssistantOpened(resume: false));
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      expect(sheet, findsOneWidget);
      expect(find.text(answered), findsNothing);
      await settle(tester);
      expect(stack.gatewayClient.visibleConversations, isEmpty);
      expect(stack.gatewayClient.conversationReads, isEmpty);
    });

    testWidgets('should show the screen once Android allows it on return', (
      tester,
    ) async {
      AssistantState access({required bool allowed}) =>
          (selected: true, screenAccess: allowed, microphone: true);
      platform.currentState = access(allowed: false);
      await launch(tester);
      await askInTrip(tester);
      expect(stack.gatewayClient.visibleConversations, {'trip'});
      expect(stack.gatewayClient.screenConversation, isNull);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      platform.currentState = access(allowed: true);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);

      expect(stack.gatewayClient.screenConversation, 'trip');
      await disconnect(tester);
    });

    for (final sheetFirst in [true, false]) {
      testWidgets('should stay right when the '
          '${sheetFirst ? 'sheet' : 'bubble panel'} closes first', (
        tester,
      ) async {
        await launch(tester);
        await bubble(tester, 'visibility', true);
        await bubble(tester, 'select', 'ferry');
        await openTrip(tester);
        expect(stack.gatewayClient.visibleConversations, {'trip'});

        if (sheetFirst) {
          await closeSheet(tester);
          expect(stack.gatewayClient.visibleConversations, {'ferry'});
          await bubble(tester, 'visibility', false);
        } else {
          await bubble(tester, 'visibility', false);
          expect(stack.gatewayClient.visibleConversations, {'trip'});
          await closeSheet(tester);
        }
        expect(stack.gatewayClient.visibleConversations, isEmpty);
      });
    }

    testWidgets('should read a reply seen in the sheet without a banner', (
      tester,
    ) async {
      await launch(tester);
      await openTrip(tester);

      await reply(tester, answered);

      expect(find.text(answered), findsWidgets);
      expect(find.byType(InAppBanner), findsNothing);
      expect(stack.gatewayClient.conversationReads, [
        (conversationId: 'trip', throughId: 7),
      ]);
    });
  });

  group('The bubble', () {
    testWidgets('should hear of news while the Mac app’s window is hidden', (
      tester,
    ) async {
      await launch(tester, androidBubbles: false);
      moveToBackground(tester);

      await reply(tester, answered);

      final chat = stack.controller.conversations.single;
      expect(edge.reports.last.news, {
        'trip': (at: chat.updatedAt, messageId: 7),
      });
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('should hear of news in a chat the assistant never '
        'had open', (tester) async {
      await launch(tester);
      await openSheet(tester);
      moveToBackground(tester);
      await closeSheet(tester);

      await reply(tester, answered);

      final chat = stack.controller.conversations.single;
      final (:news, :lastChat, :needsAnswer, :complete) = edge.reports.last;
      expect(news, {'trip': (at: chat.updatedAt, messageId: 7)});
      expect((lastChat, needsAnswer, complete), ('trip', false, false));
      expect(assistant.needsConnection, isFalse);
    });

    testWidgets('should hear of news only once Hermes is done in that chat', (
      tester,
    ) async {
      await launch(tester);
      await openSheet(tester);
      moveToBackground(tester);
      await closeSheet(tester);
      void turn(ChatTurnStatus status) => stack.gatewayClient.emitEvent(
        ChatTurnEvent(conversationId: 'trip', status: status),
      );

      turn(ChatTurnStatus.started);
      await reply(tester, answered);
      expect(edge.reports.last.news, isEmpty);

      turn(ChatTurnStatus.finished);
      await settle(tester);
      expect(edge.reports.last.news.keys, ['trip']);
    });

    testWidgets('should hear that the sheet read the news', (tester) async {
      await launch(tester);
      await reply(tester, answered);
      expect(edge.reports.last.news.keys, ['trip']);

      await openTrip(tester);

      expect(edge.reports.last.news, isEmpty);
    });

    testWidgets('should hear of the newest Inbox message until a tap on it '
        'opened the Inbox', (tester) async {
      await launch(tester);
      InboxCard card(int id) => InboxCard(
        cardId: id,
        title: 'Backup',
        content: 'Backup $id finished',
        createdAt: DateTime.utc(2026, 12, 24, id),
        isRead: false,
        conversationId: null,
      );
      stack.gatewayClient
        ..emitEvent(ChatInboxEvent(card: card(3)))
        ..emitEvent(ChatInboxEvent(card: card(4)));
      await settle(tester);

      expect(edge.reports.last.news, {
        inboxConversationId: (at: DateTime.utc(2026, 12, 24, 4), messageId: 4),
      });

      await emit(
        tester,
        const AssistantOpened(
          resume: true,
          conversationId: inboxConversationId,
        ),
      );

      expect(find.textContaining('Backup 4 finished'), findsOneWidget);
      expect(edge.reports.last.news, isEmpty);
    });

    testWidgets('should hear of a question in the last chat until it is '
        'answered, also after it was seen', (tester) async {
      await launch(tester);
      await askInTrip(tester);
      stack.gatewayClient.emitEvent(
        ChatPromptEvent(
          ChatActivePrompt(
            promptId: 'prompt:1',
            conversationId: 'trip',
            timestamp: stack.clock.now(),
            content: ChatQuestionPrompt(question: 'Which line?'),
          ),
        ),
      );
      await settle(tester);
      expect(find.text('Which line?'), findsWidgets);
      await closeSheet(tester);

      expect(edge.reports.last.news, isEmpty);
      expect(
        (edge.reports.last.lastChat, edge.reports.last.needsAnswer),
        ('trip', true),
      );

      stack.gatewayClient.emitEvent(const ChatPromptClosedEvent('prompt:1'));
      await settle(tester);
      expect(edge.reports.last.needsAnswer, isFalse);
      await disconnect(tester);
    });
  });

  group('The keyboard in the sheet', () {
    const keyboards = TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.macOS,
    });
    final search = find.descendant(of: sheet, matching: find.byType(TextField));

    Future<void> press(
      WidgetTester tester,
      LogicalKeyboardKey key, {
      bool shift = false,
    }) async {
      final modifier = usesCommandKey
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(modifier);
      await settle(tester);
    }

    Future<void> move(WidgetTester tester, {bool back = false}) =>
        usesCommandKey
        ? press(
            tester,
            back
                ? LogicalKeyboardKey.bracketLeft
                : LogicalKeyboardKey.bracketRight,
            shift: true,
          )
        : press(tester, LogicalKeyboardKey.tab, shift: back);

    bool hasFocus(WidgetTester tester, Finder field) =>
        tester.widget<TextField>(field).focusNode!.hasFocus;

    String place(WidgetTester tester) => switch (assistant.place) {
      AssistantPlace.inbox => 'inbox',
      AssistantPlace.allChats =>
        hasFocus(tester, search) ? 'search' : 'all chats',
      AssistantPlace.chat =>
        '${assistant.chat.activeConversationId ?? 'new'}'
            '${hasFocus(tester, input) ? '' : ' without focus'}',
    };

    Future<void> launchWithChats(WidgetTester tester, int count) async {
      keyboard.value = true;
      final now = stack.clock.now();
      stack.gatewayClient.syncedConversations = [
        for (var rank = 1; rank <= count; rank++)
          Conversation(
            id: 'chat-$rank',
            title: 'Chat $rank',
            updatedAt: now.subtract(Duration(minutes: rank)),
          ),
      ];
      await launch(tester);
      await openSheet(tester);
    }

    testWidgets('should go through search, Inbox and chats in a circle', (
      tester,
    ) async {
      await launchWithChats(tester, 2);

      final down = <String>[];
      for (var i = 0; i < 4; i++) {
        await move(tester);
        down.add(place(tester));
      }
      final up = <String>[];
      for (var i = 0; i < 4; i++) {
        await move(tester, back: true);
        up.add(place(tester));
      }

      expect(down, ['chat-1', 'chat-2', 'search', 'inbox']);
      expect(up, ['search', 'chat-2', 'chat-1', 'inbox']);
    }, variant: keyboards);

    testWidgets('should open a recent chat, the Inbox and a new chat', (
      tester,
    ) async {
      await launchWithChats(tester, 10);

      await press(tester, LogicalKeyboardKey.digit9);
      final ninth = place(tester);
      await press(tester, LogicalKeyboardKey.digit0);
      final inbox = place(tester);
      await press(tester, LogicalKeyboardKey.keyT);

      expect((ninth, inbox, place(tester)), ('chat-9', 'inbox', 'new'));
      expect(stack.controller.activeConversationId, isNull);
      expect(stack.controller.showingInbox, isFalse);
    }, variant: keyboards);

    testWidgets('should stay where it is when a number has no chat', (
      tester,
    ) async {
      await launchWithChats(tester, 2);
      await press(tester, LogicalKeyboardKey.digit2);

      await press(tester, LogicalKeyboardKey.digit3);

      expect(place(tester), 'chat-2');
    }, variant: keyboards);

    testWidgets('should show and hide all chats', (tester) async {
      await launchWithChats(tester, 2);

      await press(tester, LogicalKeyboardKey.keyK);
      final shown = assistant.place;
      await press(tester, LogicalKeyboardKey.keyK);

      expect((shown, place(tester)), (AssistantPlace.allChats, 'new'));
    }, variant: keyboards);

    testWidgets('should clear the search, return to the chat and close', (
      tester,
    ) async {
      await launchWithChats(tester, 2);
      await press(tester, LogicalKeyboardKey.keyL);
      await tester.enterText(search, 'Olá 東京');
      await settle(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      expect(place(tester), 'search');

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect((place(tester), platform.closes), ('new', 0));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(platform.closes, 1);
    }, variant: keyboards);

    testWidgets("should open Apollo's settings once the sheet is gone", (
      tester,
    ) async {
      await launchWithChats(tester, 2);

      await press(tester, LogicalKeyboardKey.comma);
      expect(platform.appOpenings, 1);
      expect(find.byType(SettingsScreen), findsNothing);
      await closeSheet(tester);
      expect(find.byType(SettingsScreen), findsOneWidget);

      await press(tester, LogicalKeyboardKey.comma);
      await openSheet(tester);
      await closeSheet(tester);
      expect(find.byType(SettingsScreen), findsNothing);
    }, variant: keyboards);

    testWidgets('should not open the settings later when Apollo stays away', (
      tester,
    ) async {
      await launchWithChats(tester, 2);
      platform.failure = AssistantFailure.failed;
      await press(tester, LogicalKeyboardKey.comma);
      platform.failure = null;

      await closeSheet(tester);

      expect(find.byType(SettingsScreen), findsNothing);
    }, variant: keyboards);

    testWidgets('should not mistake a volume button for a keyboard', (
      tester,
    ) async {
      await launchWithChats(tester, 2);
      keyboard.value = false;
      await tester.sendKeyEvent(LogicalKeyboardKey.audioVolumeUp);

      assistant.openConversation('chat-2');
      await settle(tester);

      expect(place(tester), 'chat-2 without focus');
    });

    testWidgets('should leave a chat without focus when it is touched', (
      tester,
    ) async {
      await launchWithChats(tester, 2);
      await press(tester, LogicalKeyboardKey.keyK);

      await tester.tap(find.text('Chat 2'));
      await settle(tester);

      expect(place(tester), 'chat-2 without focus');
    });
  });

  group('The connection in the background', () {
    testWidgets('should stay while the sheet is open and end afterwards', (
      tester,
    ) async {
      await launch(tester);
      await openSheet(tester);

      moveToBackground(tester);
      await settle(tester);
      expect(stack.delayScheduler.pending, isEmpty);

      await closeSheet(tester);
      expect(stack.delayScheduler.pending, hasLength(1));
    });

    testWidgets('should stay until the last question is answered', (
      tester,
    ) async {
      await launch(tester);
      await openTrip(tester);
      stack.gatewayClient.emitEvent(
        const ChatTurnEvent(
          conversationId: 'trip',
          status: ChatTurnStatus.started,
        ),
      );
      await settle(tester);
      moveToBackground(tester);
      await closeSheet(tester);
      expect(assistant.needsConnection, isTrue);
      expect(stack.delayScheduler.pending, isEmpty);

      await reply(tester, answered);
      stack.gatewayClient.emitEvent(
        const ChatTurnEvent(
          conversationId: 'trip',
          status: ChatTurnStatus.finished,
        ),
      );
      await settle(tester);

      expect(assistant.needsConnection, isFalse);
      expect(stack.delayScheduler.pending, hasLength(1));
    });
  });
}
