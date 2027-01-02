import 'package:apollo/appearance/presentation/ambient_animation.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/presentation/assistant_chat_row.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/conversation_avatar.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';

void main() {
  late TestChatStack stack;
  late List<String> openIds;
  late int bubbleTouches;
  late List<String> opened;
  late List<String> closed;
  late AssistantPlace place;
  AssistantCallRow? call;

  final remove = find.byKey(const ValueKey('assistant-row-remove'));
  Finder newChat() => find.bySemanticsLabel('New chat');
  Finder allChats() => find.bySemanticsLabel(RegExp('^All chats'));
  Finder circle(String id) => find.byKey(ValueKey('assistant-row-$id'));

  setUp(usePhoneSize);
  setUp(() async {
    stack = await TestChatStack.open();
    openIds = [];
    bubbleTouches = 0;
    opened = [];
    closed = [];
    place = AssistantPlace.chat;
  });

  Conversation summary(
    String id, {
    String? title,
    int age = 0,
    bool isUnread = false,
  }) => Conversation(
    id: id,
    title: title ?? 'Chat $id',
    emoji: '🍝',
    latestMessageId: 1,
    lastReadMessageId: isUnread ? 0 : 1,
    updatedAt: stack.clock.now().subtract(Duration(minutes: age)),
  );

  Future<void> connect(
    WidgetTester tester,
    List<Conversation> chats, {
    List<InboxCard> inbox = const [],
  }) async {
    stack.gatewayClient
      ..syncedConversations = chats
      ..syncedInbox = inbox;
    await tester.runAsync(() => stack.service.connect(testGatewayTarget()));
    await settleLiveStreams(tester);
  }

  /// Opens all chats but the last one.
  Future<void> connectMany(WidgetTester tester, int count) {
    openIds = [for (var i = 0; i < count; i++) '$i'];
    return connect(tester, [
      for (var i = 0; i <= count; i++) summary('$i', age: i),
    ]);
  }

  Future<void> show(
    WidgetTester tester, {
    bool animations = true,
    double keyboard = 0,
    bool fillsScreen = true,
  }) async {
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    await tester.pumpWidget(
      AmbientScope(
        child: MaterialApp(
          theme: ApolloTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: !animations),
            child: child!,
          ),
          home: StatefulBuilder(
            builder: (context, setState) => Align(
              alignment: const Alignment(0, 0.4),
              child: AssistantChatRow(
                chat: stack.controller,
                openIds: openIds,
                bubble: const ColoredBox(color: Colors.purple),
                draggedBubble: const ColoredBox(color: Colors.pink),
                bubbleLanded: true,
                place: place,
                call: call,
                margin: 8,
                onTouchBubble: () => bubbleTouches++,
                onNewChat: () {
                  opened.add('new');
                  stack.controller.startNewConversation();
                },
                onOpenChat: (id) {
                  opened.add(id);
                  stack.controller.openConversation(id);
                  setState(() => place = AssistantPlace.chat);
                },
                onCloseChat: (id) => setState(() {
                  closed.add(id);
                  openIds.remove(id);
                }),
                onClose: () => opened.add('close'),
                onDismiss: () => opened.add('dismiss'),
                onOpenAll: () {
                  opened.add('all');
                  setState(() => place = AssistantPlace.allChats);
                },
                fillsScreen: fillsScreen,
              ),
            ),
          ),
        ),
      ),
    );
    await settleLiveStreams(tester);
  }

  List<String> visible(WidgetTester tester) {
    final chats = find.bySemanticsLabel(RegExp('^Chat '));
    final byLeft = {
      for (var i = 0; i < chats.evaluate().length; i++)
        tester.getTopLeft(chats.at(i)).dx: tester
            .getSemantics(chats.at(i))
            .label
            .substring('Chat '.length),
    };
    return [for (final left in byLeft.keys.toList()..sort()) byLeft[left]!];
  }

  Future<TestGesture> hold(WidgetTester tester, String id) async {
    final gesture = await tester.startGesture(tester.getCenter(circle(id)));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 200));
    return gesture;
  }

  group('AssistantChatRow', () {
    testWidgets('should tell only touches of the bubble, even without a tap', (
      tester,
    ) async {
      await connectMany(tester, 1);
      await show(tester);

      final gesture = await tester.startGesture(tester.getCenter(newChat()));
      await gesture.cancel();
      await tester.tap(circle('0'));
      await settleLiveStreams(tester);

      expect(bubbleTouches, 1);
      expect(opened, ['0']);
    });

    for (final width in [320.0, 390.0, 840.0]) {
      for (final count in [0, 1]) {
        testWidgets('should line up $count open chats and its buttons at the '
            'right at $width dp', (tester) async {
          tester.view.physicalSize = Size(width, 844);
          await connectMany(tester, count);
          await show(tester);

          expect(visible(tester), openIds);
          expect(tester.getTopRight(allChats()).dx, width - 12);
          expect(
            tester.getTopLeft(newChat()).dx,
            width - 12 - 52 - (count + 1) * 61,
          );
        });
      }

      testWidgets('should scroll its buttons along with 50 open chats at '
          '$width dp', (tester) async {
        tester.view.physicalSize = Size(width, 844);
        await connectMany(tester, 50);
        await show(tester);
        expect(visible(tester), openIds);
        expect(tester.getTopLeft(newChat()).dx, 12);
        expect(tester.getTopLeft(allChats()).dx, greaterThan(width));

        await tester.drag(circle('1'), const Offset(-9000, 0));
        await tester.pumpAndSettle();

        expect(tester.getTopRight(newChat()).dx, lessThan(0));
        expect(tester.getTopRight(allChats()).dx, width - 12);
        expect(
          tester.getTopLeft(allChats()).dx -
              tester.getTopRight(circle('49')).dx,
          tester.getTopLeft(circle('49')).dx -
              tester.getTopRight(circle('48')).dx,
        );
      });
    }

    testWidgets('should put another chat before All chats and move the rest '
        'to the left', (tester) async {
      await connectMany(tester, 2);
      await show(tester);
      final list = tester.getCenter(allChats());
      final first = tester.getCenter(circle('0'));
      final bubble = tester.getCenter(newChat());

      openIds.add('2');
      await show(tester);
      await tester.pumpAndSettle();

      expect(visible(tester), ['0', '1', '2']);
      const step = Offset(61, 0);
      expect(tester.getCenter(allChats()), list);
      expect(tester.getCenter(circle('2')), list - step);
      expect(tester.getCenter(circle('0')), first - step);
      expect(tester.getCenter(newChat()), bubble - step);
    });

    testWidgets('should close the gap of a dragged chat from the left and '
        'keep it closed', (tester) async {
      await connectMany(tester, 3);
      await show(tester);
      List<double> places() => [
        tester.getCenter(newChat()).dx,
        tester.getCenter(circle('0')).dx,
        tester.getCenter(circle('2')).dx,
        tester.getCenter(allChats()).dx,
      ];
      final [bubble, first, last, list] = places();
      final closed = [bubble + 61, first + 61, last, list];

      final gesture = await hold(tester, '1');
      await gesture.moveTo(tester.getCenter(remove));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(places(), closed);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(places(), closed);
    });

    testWidgets('should bring the button of a new chat or of all chats into '
        'sight when it opens', (tester) async {
      await connectMany(tester, 12);
      stack.controller.openConversation('6');
      await show(tester);
      expect(newChat().hitTestable(), findsNothing);
      expect(allChats().hitTestable(), findsNothing);

      place = AssistantPlace.allChats;
      await show(tester);
      await tester.pumpAndSettle();
      expect(tester.getTopRight(allChats()).dx, 390 - 12);

      stack.controller.startNewConversation();
      place = AssistantPlace.chat;
      await show(tester);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(newChat()).dx, 12);
    });

    testWidgets('should stay where the user scrolled while all chats are '
        'open', (tester) async {
      await connectMany(tester, 12);
      place = AssistantPlace.allChats;
      await show(tester);
      await tester.drag(circle('10'), const Offset(2000, 0));
      await tester.pumpAndSettle();

      final gesture = await hold(tester, '1');
      await gesture.moveTo(tester.getCenter(remove));
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(closed, ['1']);
      expect(tester.getTopLeft(newChat()).dx, 12);
    });

    testWidgets('should bring more chats into sight when dragged sideways', (
      tester,
    ) async {
      await connectMany(tester, 8);
      await show(tester);
      expect(circle('7').hitTestable(), findsNothing);

      await tester.drag(circle('2'), const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(circle('7').hitTestable(), findsOneWidget);
      expect(circle('0').hitTestable(), findsNothing);

      await tester.drag(circle('6'), const Offset(400, 0));
      await tester.pumpAndSettle();
      expect(circle('0').hitTestable(), findsOneWidget);
      expect(opened, isEmpty);
      expect(closed, isEmpty);
    });

    testWidgets('should bring the open chat into sight', (tester) async {
      await connectMany(tester, 8);
      stack.controller.openConversation('6');
      await show(tester);
      expect(circle('6').hitTestable(), findsOneWidget);

      openIds.add('8');
      stack.controller.openConversation('8');
      await show(tester);
      await tester.pumpAndSettle();

      expect(circle('8').hitTestable(), findsOneWidget);
      expect(
        tester.getTopRight(circle('8')).dx,
        lessThan(tester.getTopLeft(find.bySemanticsLabel('All chats')).dx),
      );
    });

    testWidgets('should open a new chat, a chat and all chats, and close with '
        'a second tap', (tester) async {
      await connectMany(tester, 3);
      stack.controller.openConversation('0');
      await show(tester);

      SemanticsNode node(Pattern label) =>
          tester.getSemantics(find.bySemanticsLabel(label));

      await tester.tap(circle('1'));
      await settleLiveStreams(tester);
      expect(node('Chat 1'), isSemantics(isSelected: true));
      expect(node('New chat'), isSemantics(isSelected: false));

      await tester.tap(find.bySemanticsLabel('All chats'));
      await settleLiveStreams(tester);
      expect(node('All chats'), isSemantics(isSelected: true));
      expect(node('Chat 1'), isSemantics(isSelected: false));
      await tester.tap(find.bySemanticsLabel('All chats'));
      expect(opened, ['1', 'all', 'close']);

      await tester.tap(circle('1'));
      await settleLiveStreams(tester);
      await tester.tap(find.bySemanticsLabel('New chat'));
      await settleLiveStreams(tester);
      expect(node('New chat'), isSemantics(isSelected: true));
      await tester.tap(find.bySemanticsLabel('New chat'));
      expect(opened.skip(3), ['1', 'new', 'close']);
    });

    testWidgets('should close with a tap on the open chat, but return to it '
        'from all chats', (tester) async {
      await connectMany(tester, 2);
      await show(tester);

      await tester.tap(circle('1'));
      await settleLiveStreams(tester);
      await tester.tap(circle('1'));
      expect(opened, ['1', 'close']);

      await tester.tap(find.bySemanticsLabel('All chats'));
      await settleLiveStreams(tester);
      await tester.tap(circle('1'));
      expect(opened.skip(2), ['all', '1']);
    });

    testWidgets('should go back from the Inbox to all chats', (tester) async {
      await connectMany(tester, 1);
      place = AssistantPlace.inbox;
      await show(tester);

      await tester.tap(find.bySemanticsLabel('All chats'));

      expect(opened, ['all']);
    });

    testWidgets('should start at the newest unread chat', (tester) async {
      openIds = [for (var i = 0; i < 9; i++) '$i'];
      await connect(tester, [
        for (var i = 0; i < 9; i++)
          summary('$i', age: 9 - i, isUnread: i == 0 || i == 7),
      ]);
      await show(tester);
      expect(circle('7').hitTestable(), findsOneWidget);

      await tester.drag(circle('7'), const Offset(600, 0));
      await tester.pumpAndSettle();
      await show(tester);

      expect(circle('0').hitTestable(), findsOneWidget);
    });

    testWidgets('should say which chats work and which have a new reply', (
      tester,
    ) async {
      openIds = ['0', '1'];
      await connect(tester, [
        summary('0', title: 'رحلة إلى إسطنبول'),
        summary('1'),
      ]);
      await show(tester);
      stack.gatewayClient.emitEvent(
        const ChatTurnEvent(
          conversationId: '0',
          status: ChatTurnStatus.started,
        ),
      );
      stack.gatewayClient.emitEvent(
        ChatIncomingMessageEvent(
          IncomingChatMessage(
            conversationId: '1',
            serverMessageId: 2,
            role: ChatMessageRole.assistant,
            content: 'Done',
            createdAt: stack.clock.now(),
          ),
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);

      expect(
        find.bySemanticsLabel('رحلة إلى إسطنبول, working'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Chat 1, new reply'), findsOneWidget);
      expect(find.bySemanticsLabel('All chats'), findsOneWidget);
    });

    void startTurn(String id) => stack.gatewayClient.emitEvent(
      ChatTurnEvent(conversationId: id, status: ChatTurnStatus.started),
    );

    testWidgets('should turn the rings of working chats together, 30 times a '
        'second', (tester) async {
      await connectMany(tester, 12);
      await show(tester);
      startTurn('0');
      startTurn('1');
      await settleLiveStreams(tester, settleAnimations: false);

      expect(
        await countFrames(tester, const Duration(seconds: 1)),
        closeTo(30, 1),
      );
    });

    testWidgets('should hold the rings still when animations are off', (
      tester,
    ) async {
      openIds = ['0'];
      await connect(tester, [summary('0')]);
      await show(tester, animations: false);
      startTurn('0');
      await settleLiveStreams(tester, settleAnimations: false);

      expect(find.bySemanticsLabel('Chat 0, working'), findsOneWidget);
      expect(await countFrames(tester, const Duration(seconds: 1)), 0);
    });

    testWidgets('should point to All chats for news in a chat without a '
        'circle', (tester) async {
      openIds = ['0'];
      await connect(tester, [summary('0'), summary('1')]);
      await show(tester);

      stack.gatewayClient.emitEvent(
        ChatIncomingMessageEvent(
          IncomingChatMessage(
            conversationId: '1',
            serverMessageId: 2,
            role: ChatMessageRole.assistant,
            content: 'Done',
            createdAt: stack.clock.now(),
          ),
        ),
      );
      await settleLiveStreams(tester);

      expect(find.bySemanticsLabel('All chats, something new'), findsOneWidget);
    });

    testWidgets('should point to All chats for an unread Inbox', (
      tester,
    ) async {
      await connect(
        tester,
        const [],
        inbox: [
          InboxCard(
            cardId: 1,
            title: 'Backup',
            conversationId: null,
            content: 'Backup finished',
            createdAt: stack.clock.now(),
            isRead: false,
          ),
        ],
      );
      await show(tester);

      expect(find.bySemanticsLabel('All chats, something new'), findsOneWidget);
    });

    testWidgets('should close a chat dropped on the X and fill its place', (
      tester,
    ) async {
      await connectMany(tester, 6);
      await show(tester);
      expect(remove, findsNothing);

      final gesture = await hold(tester, '1');
      expect(remove, findsOneWidget);
      await gesture.moveTo(tester.getCenter(remove) + const Offset(20, -20));
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(remove, findsNothing);
      expect(visible(tester), ['0', '2', '3', '4', '5']);
      expect(closed, ['1']);
      expect(opened, isEmpty);
    });

    testWidgets('should close a chat dragged straight down to the X', (
      tester,
    ) async {
      await connectMany(tester, 3);
      await show(tester);

      final gesture = await tester.startGesture(tester.getCenter(circle('1')));
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      await gesture.moveTo(tester.getCenter(remove));
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(visible(tester), ['0', '2']);
      expect(closed, ['1']);
    });

    testWidgets('should put a chat back that is dropped elsewhere', (
      tester,
    ) async {
      await connectMany(tester, 4);
      await show(tester);
      final place = tester.getCenter(circle('1'));

      final gesture = await hold(tester, '1');
      await gesture.moveBy(const Offset(40, -200));
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(remove, findsNothing);
      expect(visible(tester), ['0', '1', '2', '3']);
      expect(tester.getCenter(circle('1')), place);
    });

    for (final (name, id) in [('the bubble', 'new'), ('All chats', 'all')]) {
      testWidgets('should dismiss the assistant with $name on the X', (
        tester,
      ) async {
        await connectMany(tester, 2);
        await show(tester);

        final gesture = await tester.startGesture(tester.getCenter(circle(id)));
        await gesture.moveBy(const Offset(0, 30));
        await tester.pump();
        await gesture.moveTo(tester.getCenter(remove));
        await tester.pump(const Duration(milliseconds: 200));
        expect(opened, isEmpty);
        await gesture.up();
        await tester.pumpAndSettle();

        expect(opened, ['dismiss']);
        expect(closed, isEmpty);
        expect(remove, findsNothing);
      });

      testWidgets('should put $name back that is dropped elsewhere', (
        tester,
      ) async {
        await connectMany(tester, 2);
        await show(tester);
        final before = tester.getCenter(circle(id));

        final gesture = await hold(tester, id);
        await gesture.moveBy(const Offset(-20, -200));
        await tester.pump(const Duration(milliseconds: 200));
        await gesture.up();
        await tester.pumpAndSettle();

        expect(opened, isEmpty);
        expect(remove, findsNothing);
        expect(tester.getCenter(circle(id)), before);
        expect(circle(id).hitTestable(), findsOneWidget);
      });
    }

    testWidgets('should reach the X with a button that scrolled into sight', (
      tester,
    ) async {
      await connectMany(tester, 12);
      place = AssistantPlace.allChats;
      await show(tester);
      await tester.pumpAndSettle();

      final gesture = await hold(tester, 'all');
      await gesture.moveTo(tester.getCenter(remove));
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(opened, ['dismiss']);
    });

    testWidgets('should put a chat back when Android takes the touch away', (
      tester,
    ) async {
      await connectMany(tester, 2);
      await show(tester);

      final gesture = await hold(tester, '1');
      await gesture.cancel();
      await tester.pumpAndSettle();

      expect(remove, findsNothing);
      expect(visible(tester), ['0', '1']);
    });

    testWidgets('should close a chat that was out of sight at first', (
      tester,
    ) async {
      await connectMany(tester, 8);
      await show(tester);
      await tester.drag(circle('2'), const Offset(-400, 0));
      await tester.pumpAndSettle();
      final last = tester.getCenter(circle('7'));

      final gesture = await hold(tester, '6');
      await gesture.moveTo(tester.getCenter(remove));
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(closed, ['6']);
      expect(tester.getCenter(circle('7')).dx, closeTo(last.dx, 0.1));
    });

    testWidgets('should keep the X above the keyboard', (tester) async {
      await connectMany(tester, 1);
      await show(tester, keyboard: 300);

      final gesture = await hold(tester, '0');
      expect(tester.getBottomLeft(remove).dy, lessThan(844 - 300));
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('should let TalkBack close a chat', (tester) async {
      await connectMany(tester, 2);
      await show(tester);

      tester.semantics.customAction(
        find.semantics.byLabel('Chat 0'),
        const CustomSemanticsAction(label: 'Remove from row'),
      );
      await tester.pumpAndSettle();

      expect(visible(tester), ['1']);
    });

    testWidgets('should let TalkBack dismiss the assistant', (tester) async {
      await connectMany(tester, 1);
      await show(tester);
      const dismiss = CustomSemanticsAction(label: 'Dismiss the assistant');

      tester.semantics
        ..customAction(find.semantics.byLabel('New chat'), dismiss)
        ..customAction(find.semantics.byLabel('All chats'), dismiss);

      expect(opened, ['dismiss', 'dismiss']);
    });

    group('with a mouse', () {
      final computers = TargetPlatformVariant.only(TargetPlatform.macOS);

      Future<TestGesture> press(WidgetTester tester, Finder target) =>
          tester.startGesture(
            tester.getCenter(target),
            kind: PointerDeviceKind.mouse,
          );

      Future<void> turnWheel(
        WidgetTester tester,
        Finder target,
        double distance,
      ) async {
        final wheel = TestPointer(1, PointerDeviceKind.mouse)
          ..hover(tester.getCenter(target));
        await tester.sendEventToBinding(wheel.scroll(Offset(0, distance)));
        await tester.pumpAndSettle();
      }

      testWidgets('should bring more chats into sight with the wheel', (
        tester,
      ) async {
        await connectMany(tester, 8);
        await show(tester);
        expect(circle('7').hitTestable(), findsNothing);

        await turnWheel(tester, circle('2'), 400);
        expect(circle('7').hitTestable(), findsOneWidget);
        expect(circle('0').hitTestable(), findsNothing);

        await turnWheel(tester, circle('6'), -400);
        expect(circle('0').hitTestable(), findsOneWidget);
      }, variant: computers);

      testWidgets('should scroll sideways on a trackpad, and not lift a chat '
          'when the fingers go up or down', (tester) async {
        await connectMany(tester, 8);
        await show(tester);
        Future<void> swipe(Offset distance) async {
          await tester.trackpadFling(circle('3'), distance, 500);
          expect(remove, findsNothing);
          await tester.pumpAndSettle();
        }

        await swipe(const Offset(0, 200));
        expect(closed, isEmpty);
        expect(circle('7').hitTestable(), findsNothing);

        await swipe(const Offset(-400, 0));
        expect(circle('7').hitTestable(), findsOneWidget);
      }, variant: computers);

      for (final (name, direction) in const [
        ('sideways', Offset(30, 0)),
        ('up', Offset(0, -30)),
        ('down', Offset(0, 30)),
      ]) {
        testWidgets('should lift a chat at once when dragged $name', (
          tester,
        ) async {
          await connectMany(tester, 8);
          await show(tester);

          final mouse = await press(tester, circle('1'));
          await mouse.moveBy(direction);
          await tester.pump();
          await mouse.moveTo(tester.getCenter(remove));
          await tester.pump(const Duration(milliseconds: 200));
          await mouse.up();
          await tester.pumpAndSettle();

          expect(closed, ['1']);
          expect(opened, isEmpty);
        }, variant: computers);
      }

      testWidgets(
        'should open a chat although the hand shook or took its time',
        (tester) async {
          await connectMany(tester, 2);
          await show(tester);

          final mouse = await press(tester, circle('1'));
          await mouse.moveBy(const Offset(2, 3));
          await tester.pump(const Duration(seconds: 1));
          expect(remove, findsNothing);
          await mouse.up();
          await settleLiveStreams(tester);

          expect(opened, ['1']);
        },
        variant: computers,
      );

      testWidgets('should name the button that it points at', (tester) async {
        await connectMany(tester, 2);
        await show(tester);
        expect(find.text('Chat 1'), findsNothing);

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(circle('1')));
        await tester.pumpAndSettle();
        expect(find.text('Chat 1'), findsOneWidget);

        await mouse.moveTo(Offset.zero);
        await tester.pumpAndSettle();
        expect(find.text('Chat 1'), findsNothing);
      }, variant: computers);

      testWidgets(
        'should keep a chat in sight that is dragged out of a window',
        (tester) async {
          await connectMany(tester, 2);
          await show(tester, fillsScreen: false);

          final mouse = await press(tester, circle('1'));
          await mouse.moveTo(const Offset(-500, -500));
          await tester.pump(const Duration(milliseconds: 200));

          final faces = find.byType(ConversationAvatar);
          expect(
            faces.evaluate().map(
              (face) => tester.getCenter(find.byWidget(face.widget)),
            ),
            contains(within(distance: 2, from: const Offset(26, 26))),
          );
          await mouse.up();
          await tester.pumpAndSettle();
          expect(closed, isEmpty);
        },
        variant: computers,
      );
    });
  });
}
