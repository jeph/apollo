import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/sheet_place.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_sheet.dart';
import 'package:apollo/assistant/presentation/assistant_surface.dart';
import 'package:apollo/assistant/presentation/assistant_window.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:apollo/desktop/presentation/window_state.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/appearance_fakes.dart';
import '../../support/assistant_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/live_fakes.dart';

const SheetPlace _place = (
  width: 720,
  height: 900,
  center: (display: 'laptop', point: (x: 750, y: 550)),
  insets: (side: 32, top: 32, bottom: 80),
);

void main() {
  group('AssistantWindow', () {
    late TestChatStack stack;
    late FakeAssistantPlatform platform;
    late AssistantController assistant;
    late ClickableBox clickable;
    late int timesLeft;

    setUp(() async {
      stack = await TestChatStack.open();
      platform = FakeAssistantPlatform()..handsBubbleOver = false;
      assistant = await buildTestAssistant(stack, platform);
      timesLeft = 0;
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

    Future<void> open(
      WidgetTester tester, {
      ValueNotifier<AppWindowState?>? state,
    }) async {
      tester.view
        ..physicalSize = const Size(720, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final window = AssistantWindow(
        controller: assistant,
        surface: AssistantSurface(
          assistant: assistant,
          primary: stack.controller,
        ),
        appearance: AppearanceController(
          repository: MemoryAppearanceRepository(),
        ),
        place: ValueNotifier(_place),
        onMoved: (area) => clickable = area,
        onLeft: () => timesLeft++,
        fileDrags: const Stream.empty(),
        bubble: (lives: const SizedBox(), dragged: const SizedBox()),
      );
      await tester.pumpWidget(
        state == null ? window : WindowStateScope(state: state, child: window),
      );
      platform.emit(const AssistantOpened(resume: true));
      await settle(tester);
    }

    testWidgets('should take clicks only where the sheet rests', (
      tester,
    ) async {
      await open(tester);

      expect(clickable.left, 40);
      expect(clickable.width, 640);
      expect(clickable.top + clickable.height, 812);
      expect(clickable.top, greaterThan(32));
    });

    testWidgets('should take clicks everywhere while a dialog is open', (
      tester,
    ) async {
      await open(tester);
      final resting = clickable;
      final context = tester.element(find.byType(AssistantSheet));
      showDialog<void>(context: context, builder: (_) => const Text('Dialog'));
      await settle(tester);

      expect(
        clickable,
        const ClickableBox(left: 0, top: 0, width: 720, height: 900),
      );

      Navigator.of(context).pop();
      await settle(tester);
      expect(clickable, resting);
    });

    testWidgets('should notice what was allowed in the settings meanwhile', (
      tester,
    ) async {
      await open(tester);
      final binding = tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      final reads = platform.stateReads;

      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);

      expect(platform.stateReads, reads + 1);
    });

    group('on a computer', () {
      final computers = TargetPlatformVariant.only(TargetPlatform.macOS);
      final composer = find.byKey(const ValueKey('chat-composer-input'));

      /// Like keys, this only reaches a field that listens to them.
      Future<String> type(WidgetTester tester, String text) async {
        tester.testTextInput.enterText(text);
        await tester.pump();
        return tester.widget<TextField>(composer).controller!.text;
      }

      testWidgets(
        'should leave news for the phone while the sheet lacks focus',
        (tester) async {
          final state = ValueNotifier<AppWindowState?>((
            isVisible: true,
            hasFocus: true,
          ));
          addTearDown(state.dispose);
          await open(tester, state: state);
          await tester.runAsync(() async => assistant.openConversation('trip'));
          await settle(tester);
          state.value = (isVisible: true, hasFocus: false);
          stack.gatewayClient
            ..emitEvent(
              ChatIncomingMessageEvent(
                IncomingChatMessage(
                  conversationId: 'trip',
                  serverMessageId: 7,
                  role: ChatMessageRole.assistant,
                  content: 'All aboard',
                  createdAt: stack.clock.now(),
                ),
                eventId: 'reply-7',
              ),
            )
            ..emitEvent(
              const ChatTurnEvent(
                conversationId: 'trip',
                status: ChatTurnStatus.failed,
                eventId: 'failure-7',
              ),
            );
          await settle(tester);
          expect(stack.gatewayClient.acknowledgedEventIds, isEmpty);
          expect(stack.gatewayClient.conversationReads, isEmpty);

          state.value = (isVisible: true, hasFocus: true);
          await settle(tester);
          expect(stack.gatewayClient.conversationReads, [
            (conversationId: 'trip', throughId: 7),
          ]);
        },
        variant: computers,
      );

      testWidgets('should be ready to type in the chat from before', (
        tester,
      ) async {
        await open(tester);
        expect(await type(tester, 'Hello'), 'Hello');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(tester);
        expect(await type(tester, 'And then?'), 'And then?');

        platform.emit(const AssistantClosed());
        await settle(tester);
        platform.emit(const AssistantOpened(resume: true));
        await settle(tester);

        expect(assistant.isNewChat, isFalse);
        expect(await type(tester, 'Go on'), 'Go on');
      }, variant: computers);

      testWidgets('should be ready to type again after all chats', (
        tester,
      ) async {
        await open(tester);
        assistant.showPlace(AssistantPlace.allChats);
        await settle(tester);
        expect(composer, findsNothing);

        assistant.showPlace(AssistantPlace.chat);
        await settle(tester);

        expect(await type(tester, 'Hello'), 'Hello');
      }, variant: computers);
    });

    testWidgets('should take clicks everywhere while a menu is open', (
      tester,
    ) async {
      await open(tester);
      final resting = clickable;
      await tester.tap(find.byTooltip('Attach photos or files'));
      await settle(tester);

      expect(find.text('Screenshot'), findsOneWidget);
      expect(clickable.height, 900);

      await tester.tap(find.byTooltip('Attach photos or files'));
      await settle(tester);
      expect(clickable, resting);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    group('with a mouse', () {
      final computers = TargetPlatformVariant.only(TargetPlatform.macOS);
      final composer = find.byKey(const ValueKey('chat-composer-input'));
      final newChat = find.byKey(const ValueKey('assistant-row-new'));
      final target = find.byKey(const ValueKey('assistant-row-remove'));

      bool isTyping(WidgetTester tester) => tester
          .state<EditableTextState>(
            find.descendant(of: composer, matching: find.byType(EditableText)),
          )
          .widget
          .focusNode
          .hasFocus;

      Future<TestGesture> lift(WidgetTester tester) async {
        final mouse = await tester.startGesture(
          tester.getCenter(newChat),
          kind: PointerDeviceKind.mouse,
        );
        await mouse.moveBy(const Offset(0, 40));
        await tester.pump();
        return mouse;
      }

      testWidgets('should show the X above the Dock', (tester) async {
        await open(tester);

        final mouse = await lift(tester);
        expect(tester.getBottomLeft(target).dy, lessThan(900 - 80));
        await mouse.moveTo(tester.getCenter(target));
        await settle(tester);
        await mouse.up();
        await settle(tester);

        expect(platform.dismissals, 1);
      }, variant: computers);

      testWidgets('should put back what is held on the X when the sheet goes', (
        tester,
      ) async {
        await open(tester);
        final mouse = await lift(tester);
        await mouse.moveTo(tester.getCenter(target));
        await settle(tester);

        platform.emit(const AssistantClosed());
        await settle(tester);
        await mouse.up();
        await settle(tester);

        expect(platform.dismissals, 0);
      }, variant: computers);

      testWidgets('should close with Esc while it shows the name of a button', (
        tester,
      ) async {
        await open(tester);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        final shown = find.text('New chat');
        final before = tester.widgetList(shown).length;
        await mouse.moveTo(tester.getCenter(newChat));
        await settle(tester);
        expect(shown, findsNWidgets(before + 1));

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);

        expect(platform.closes, 1);
        await settle(tester);
      }, variant: computers);

      testWidgets('should keep the text field ready after a drag or a click '
          'beside it', (tester) async {
        await open(tester);
        expect(isTyping(tester), isTrue);

        final mouse = await lift(tester);
        await mouse.up();
        await settle(tester);
        expect(isTyping(tester), isTrue);

        await tester.tap(
          find
              .descendant(
                of: find.byType(AssistantSheet),
                matching: find.text('New chat'),
              )
              .last,
          kind: PointerDeviceKind.mouse,
        );
        await settle(tester);
        expect(isTyping(tester), isTrue);
      }, variant: computers);

      testWidgets('should close when a mouse drags it down', (tester) async {
        await open(tester);

        final mouse = await tester.startGesture(
          tester.getCenter(find.text('New chat')),
          kind: PointerDeviceKind.mouse,
        );
        await mouse.moveBy(const Offset(0, 300));
        await mouse.up();
        await settle(tester);

        expect(platform.closes, 1);
      }, variant: computers);

      testWidgets('should stay where it is when two fingers scroll', (
        tester,
      ) async {
        await open(tester);
        final resting = clickable;

        await tester.trackpadFling(
          find.text('New chat'),
          const Offset(0, 300),
          1000,
        );
        await settle(tester);

        expect(clickable, resting);
        expect(platform.closes, 0);
      }, variant: computers);
    });

    testWidgets('should close with Esc', (tester) async {
      await open(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);

      expect(platform.closes, 1);
    });

    testWidgets('should slide out before it says that it left', (tester) async {
      await open(tester);
      final resting = clickable;

      platform.emit(const AssistantClosed());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 60));
      expect(timesLeft, 0);
      expect(clickable.top, greaterThan(resting.top));

      await settle(tester);
      expect(timesLeft, 1);
    });
  });
}
