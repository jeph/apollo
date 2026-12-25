import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/chat_shell.dart';
import 'package:apollo/chat/presentation/conversation_selection_bar.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/appearance_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/pairing_fakes.dart';

const _phone = Size(390, 844);
const _unfolded = Size(890, 626);
const _desktopWindow = Size(1240, 800);
const _desktop = TargetPlatformVariant({
  TargetPlatform.macOS,
  TargetPlatform.windows,
});

final Finder _list = find.byType(ConversationsScreen);
final Finder _search = find.descendant(
  of: _list,
  matching: find.byType(TextField),
);
final Finder _bar = find.byType(ConversationSelectionBar);

Finder _row(String id) => find.byKey(ValueKey('conversation-row-$id'));
Finder _inBar(String text) =>
    find.descendant(of: _bar, matching: find.text(text));
Finder _inDialog(String text) =>
    find.descendant(of: find.byType(AlertDialog), matching: find.text(text));

void main() {
  late TestChatStack stack;

  setUp(() async {
    stack = await TestChatStack.open(
      initialTime: DateTime(2026, 12, 10, 19, 26),
    );
    stack.gatewayClient.syncedConversations = [
      for (final (id, title, updatedAt) in [
        ('dinner', 'Dinner on Saturday', DateTime(2026, 12, 10, 19)),
        ('lisbon', 'Lisbon in March', DateTime(2026, 12, 10, 16)),
        ('sprinkler', 'Sprinkler schedule', DateTime(2026, 12, 9, 15)),
        ('lease', 'Lease renewal', DateTime(2026, 12, 7, 10)),
        ('router', 'Router keeps dropping', DateTime(2026, 12, 5, 10)),
      ])
        ChatConversationSummary(
          conversationId: id,
          title: title,
          latestMessageId: 1,
          latestMessagePreview: 'About $id',
          createdAt: updatedAt,
          updatedAt: updatedAt,
        ),
    ];
  });
  tearDown(() => stack.dispose());

  Set<String> picked() => {
    for (final id in ['dinner', 'lisbon', 'sprinkler', 'lease', 'router'])
      if (find
          .descendant(
            of: _row(id),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is SelectionMark &&
                  widget.state == SelectionMarkState.all,
            ),
          )
          .evaluate()
          .isNotEmpty)
        id,
  };

  Future<void> launch(
    WidgetTester tester,
    Size size, {
    double textScale = 1,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final appearance = AppearanceController(
      repository: MemoryAppearanceRepository(),
    );
    addTearDown(appearance.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ApolloTheme.dark(),
        home: ChatShell(
          appearanceController: appearance,
          chatController: stack.controller,
          gateway: buildTestPairedGateway(),
          onCheckConnection: () {},
          onPairDifferentGateway: () {},
          onUnpair: () {},
        ),
      ),
    );
    await settleLiveStreams(tester);
    if (_list.evaluate().isNotEmpty) return;
    await tester.tap(
      find.byTooltip(size.width < 600 ? 'Conversations' : 'Expand sidebar'),
    );
    await settleLiveStreams(tester);
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await settleLiveStreams(tester);
  }

  Future<void> hold(WidgetTester tester, String id) async {
    await tester.longPress(_row(id));
    await settleLiveStreams(tester);
  }

  Future<void> confirm(WidgetTester tester) async {
    await tap(tester, _inBar('Delete'));
    await tap(tester, _inDialog('Delete'));
  }

  Future<void> startTurn(WidgetTester tester, String id) async {
    stack.gatewayClient.emitEvent(
      ChatTurnEvent(
        conversationId: id,
        status: ChatTurnStatus.started,
        timestamp: stack.clock.now(),
      ),
    );
    await settleLiveStreams(tester, settleAnimations: false);
  }

  group('Picking conversations', () {
    testWidgets('should start on hold and end when the last is tapped off', (
      tester,
    ) async {
      await launch(tester, _phone);

      await hold(tester, 'sprinkler');
      expect(picked(), {'sprinkler'});
      expect(_inBar('Sprinkler schedule'), findsOneWidget);
      expect(find.byTooltip('Rename'), findsOneWidget);

      await tap(tester, _row('router'));
      expect(picked(), {'sprinkler', 'router'});
      expect(_inBar('2 selected'), findsOneWidget);
      expect(find.byTooltip('Rename'), findsNothing);

      await tap(tester, _row('sprinkler'));
      await tap(tester, _row('router'));
      expect(_bar, findsNothing);
      expect(stack.controller.activeConversationId, isNull);

      await tap(tester, _row('router'));
      expect(stack.controller.activeConversationId, 'router');
    });

    for (final (name, size) in [
      ('phone', _phone),
      ('unfolded', _unfolded),
      ('desktop', _desktopWindow),
    ]) {
      testWidgets(
        'should not move any row on $name',
        (tester) async {
          await launch(tester, size);
          final rows = ['dinner', 'lisbon', 'sprinkler', 'lease'];
          final before = [for (final id in rows) tester.getRect(_row(id))];

          await hold(tester, 'sprinkler');

          expect([for (final id in rows) tester.getRect(_row(id))], before);
        },
        variant: TargetPlatformVariant.only(
          name == 'desktop' ? TargetPlatform.macOS : TargetPlatform.android,
        ),
      );
    }

    testWidgets('should pick a whole group except chats Hermes is working on', (
      tester,
    ) async {
      await launch(tester, _phone);
      await startTurn(tester, 'dinner');
      await tester.longPress(_row('lease'));
      await settleLiveStreams(tester, settleAnimations: false);

      await tester.tap(find.text('Today'));
      await settleLiveStreams(tester, settleAnimations: false);
      expect(picked(), {'lease', 'lisbon'});

      await tester.tap(find.text('Today'));
      await settleLiveStreams(tester, settleAnimations: false);
      expect(picked(), {'lease'});
    });

    testWidgets('should keep the selection while searching', (tester) async {
      await launch(tester, _phone);
      await hold(tester, 'sprinkler');

      await tester.enterText(_search, 'router');
      await settleLiveStreams(tester);
      expect(_row('sprinkler'), findsNothing);
      await tap(tester, _row('router'));

      expect(_inBar('2 selected'), findsOneWidget);
    });

    testWidgets('should clear on Back before leaving the list', (tester) async {
      await launch(tester, _phone);
      await hold(tester, 'sprinkler');

      await tester.binding.handlePopRoute();
      await settleLiveStreams(tester);
      expect(_bar, findsNothing);
      expect(_list, findsOneWidget);

      await tester.binding.handlePopRoute();
      await settleLiveStreams(tester);
      expect(_list, findsNothing);
    });

    testWidgets('should forget the selection when the list is closed', (
      tester,
    ) async {
      await launch(tester, _phone);
      await hold(tester, 'sprinkler');

      await tap(tester, find.byTooltip('Close conversations'));
      await tap(tester, find.byTooltip('Conversations'));

      expect(_bar, findsNothing);
    });

    testWidgets('should survive folding and unfolding', (tester) async {
      await launch(tester, _unfolded);
      await hold(tester, 'sprinkler');
      await tap(tester, _row('lisbon'));

      tester.view.physicalSize = const Size(466, 678);
      await settleLiveStreams(tester);
      expect(picked(), {'sprinkler', 'lisbon'});
      expect(_inBar('2 selected').hitTestable(), findsOneWidget);

      tester.view.physicalSize = _unfolded;
      await settleLiveStreams(tester);
      expect(picked(), {'sprinkler', 'lisbon'});
      expect(find.byTooltip('Collapse sidebar'), findsOneWidget);
    });

    testWidgets('should drop a chat that another device deletes', (
      tester,
    ) async {
      await launch(tester, _phone);
      await hold(tester, 'sprinkler');
      await tap(tester, _row('lisbon'));

      stack.gatewayClient.emitEvent(
        ChatConversationEvent(
          conversationId: 'sprinkler',
          action: ChatConversationAction.deleted,
          timestamp: stack.clock.now(),
        ),
      );
      await settleLiveStreams(tester);

      expect(_inBar('Lisbon in March'), findsOneWidget);
    });

    testWidgets('should bring a row out from behind the bar', (tester) async {
      await launch(tester, const Size(390, 520));

      await hold(tester, 'sprinkler');

      expect(
        tester.getRect(_row('sprinkler')).bottom,
        lessThanOrEqualTo(tester.getRect(_bar).top),
      );
    });

    testWidgets('should fit a narrow sidebar with large text', (tester) async {
      final font = FontLoader(apolloSansFontFamily)
        ..addFont(rootBundle.load('assets/fonts/PlusJakartaSans-Regular.ttf'));
      await tester.runAsync(font.load);
      await launch(tester, const Size(700, 800), textScale: 2);
      stack.gatewayClient.refusedDeletions.add('dinner');
      await hold(tester, 'dinner');

      await confirm(tester);

      expect(_inBar('Try again').hitTestable(), findsOneWidget);
      expect(find.byTooltip('Rename').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Deleting picked conversations', () {
    testWidgets('should delete all of them once confirmed', (tester) async {
      await launch(tester, _phone);
      await hold(tester, 'sprinkler');
      await tap(tester, _row('lease'));
      await tap(tester, _row('router'));

      await tap(tester, _inBar('Delete'));
      expect(_inDialog('Delete 3 conversations?'), findsOneWidget);
      expect(
        _inDialog(
          '"Sprinkler schedule", "Lease renewal" and "Router keeps dropping" '
          'will be deleted from Hermes and this phone.',
        ),
        findsOneWidget,
      );
      await tap(tester, _inDialog('Cancel'));
      expect(stack.gatewayClient.deleteRequests, isEmpty);
      expect(picked(), {'sprinkler', 'lease', 'router'});

      await confirm(tester);
      expect(stack.gatewayClient.deleteRequests, [
        'sprinkler',
        'lease',
        'router',
      ]);
      expect(_row('sprinkler'), findsNothing);
      expect(_row('lisbon'), findsOneWidget);
      expect(_bar, findsNothing);
    });

    testWidgets('should keep and name a chat Hermes is working on', (
      tester,
    ) async {
      await launch(tester, _phone);
      await startTurn(tester, 'dinner');
      await tester.longPress(_row('dinner'));
      await settleLiveStreams(tester, settleAnimations: false);
      expect(_inBar('Hermes is working'), findsOneWidget);
      await tester.tap(_inBar('Delete'));
      await settleLiveStreams(tester, settleAnimations: false);
      expect(find.byType(AlertDialog), findsNothing);

      await tester.tap(_row('lisbon'));
      await settleLiveStreams(tester, settleAnimations: false);
      await tester.tap(_inBar('Delete'));
      await settleLiveStreams(tester, settleAnimations: false);
      expect(
        _inDialog(
          '"Dinner on Saturday" will stay because Hermes is still working.',
        ),
        findsOneWidget,
      );
      await tester.tap(_inDialog('Delete'));
      await settleLiveStreams(tester, settleAnimations: false);

      expect(stack.gatewayClient.deleteRequests, ['lisbon']);
      expect(_row('dinner'), findsOneWidget);
      expect(_bar, findsNothing);
    });

    testWidgets('should leave only the failed ones picked to try again', (
      tester,
    ) async {
      await launch(tester, _phone);
      stack.gatewayClient.refusedDeletions.add('lease');
      await hold(tester, 'sprinkler');
      await tap(tester, _row('lease'));

      await confirm(tester);
      expect(_row('sprinkler'), findsNothing);
      expect(picked(), {'lease'});
      expect(_inBar('Not deleted'), findsOneWidget);

      stack.gatewayClient.refusedDeletions.clear();
      await tap(tester, _inBar('Try again'));
      await tap(tester, _inDialog('Delete'));
      expect(_row('lease'), findsNothing);
    });

    testWidgets('should finish when the phone is folded meanwhile', (
      tester,
    ) async {
      await launch(tester, _unfolded);
      final pending = stack.gatewayClient.pendingDelete = Completer<void>();
      stack.gatewayClient.refusedDeletions.add('lisbon');
      await hold(tester, 'sprinkler');
      await tap(tester, _row('lisbon'));
      await confirm(tester);
      expect(_inBar('Deleting…'), findsOneWidget);

      tester.view.physicalSize = const Size(466, 678);
      await settleLiveStreams(tester);
      pending.complete();
      await settleLiveStreams(tester);

      expect(_row('sprinkler'), findsNothing);
      expect(picked(), {'lisbon'});
      expect(_inBar('Not deleted'), findsOneWidget);
    });

    testWidgets('should wait until Hermes is back online', (tester) async {
      await launch(tester, _phone);
      await hold(tester, 'sprinkler');

      await tester.runAsync(stack.gatewayClient.disconnect);
      await settleLiveStreams(tester);
      await tap(tester, _inBar('Delete'));

      expect(_inBar('Hermes is offline'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('should not reopen a deleted chat when the open one goes', (
      tester,
    ) async {
      await launch(tester, _unfolded);
      for (final id in ['lisbon', 'sprinkler', 'lease']) {
        await tap(tester, _row(id));
      }
      final opened = <String?>[];
      void record() => opened.add(stack.controller.activeConversationId);
      await hold(tester, 'lease');
      await tap(tester, _row('sprinkler'));
      stack.controller.addListener(record);
      addTearDown(() => stack.controller.removeListener(record));

      await confirm(tester);

      expect(stack.controller.activeConversationId, 'lisbon');
      expect(opened, isNot(contains('sprinkler')));
    });
  });

  group('Mouse and keyboard', () {
    final modifier = {
      TargetPlatform.macOS: LogicalKeyboardKey.metaLeft,
      TargetPlatform.windows: LogicalKeyboardKey.controlLeft,
    };

    Future<void> clickWith(
      WidgetTester tester,
      LogicalKeyboardKey key,
      String id,
    ) async {
      await tester.sendKeyDownEvent(key);
      await tester.tap(_row(id), kind: PointerDeviceKind.mouse);
      await tester.sendKeyUpEvent(key);
      await settleLiveStreams(tester);
    }

    testWidgets('should pick with the circle that hovering shows', (
      tester,
    ) async {
      await launch(tester, _desktopWindow);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      final before = tester.getRect(_row('lease'));

      await mouse.moveTo(tester.getCenter(_row('lease')));
      await tester.pumpAndSettle();
      final circle = find.descendant(
        of: _row('lease'),
        matching: find.byType(SelectionMark),
      );
      expect(tester.getRect(_row('lease')), before);
      await tester.tap(circle, kind: PointerDeviceKind.mouse);
      await settleLiveStreams(tester);

      expect(picked(), {'lease'});
      expect(stack.controller.activeConversationId, isNull);
    }, variant: _desktop);

    testWidgets('should pick with a right-click or a modifier click', (
      tester,
    ) async {
      await launch(tester, _desktopWindow);

      await tester.tap(
        _row('lease'),
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await settleLiveStreams(tester);
      await tap(tester, find.byTooltip('Clear selection'));
      await clickWith(tester, modifier[defaultTargetPlatform]!, 'router');

      expect(picked(), {'router'});
      expect(stack.controller.activeConversationId, isNull);
    }, variant: _desktop);

    testWidgets('should pick a range from the open chat with Shift', (
      tester,
    ) async {
      await launch(tester, _desktopWindow);
      await tap(tester, _row('lisbon'));

      await clickWith(tester, LogicalKeyboardKey.shiftLeft, 'lease');

      expect(picked(), {'lisbon', 'sprinkler', 'lease'});
      expect(stack.controller.activeConversationId, 'lisbon');
    }, variant: _desktop);

    testWidgets('should pick all, delete and clear from the keyboard', (
      tester,
    ) async {
      await launch(tester, _desktopWindow);
      final command = modifier[defaultTargetPlatform]!;
      await clickWith(tester, command, 'router');

      await tester.sendKeyDownEvent(command);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(command);
      await tester.pumpAndSettle();
      expect(_inBar('5 selected'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(
        _inDialog(
          '"Dinner on Saturday", "Lisbon in March" and 3 more will be deleted '
          'from Hermes and this computer.',
        ),
        findsOneWidget,
      );
      final dialog = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Material),
      );
      expect(tester.getSize(dialog.first).width, 400);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(_inBar('5 selected'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_bar, findsNothing);
      expect(stack.gatewayClient.deleteRequests, isEmpty);
    }, variant: _desktop);

    testWidgets('should leave Backspace to the search field', (tester) async {
      await launch(tester, _desktopWindow);
      await clickWith(tester, modifier[defaultTargetPlatform]!, 'router');
      await tester.tap(_search);
      await tester.enterText(_search, 'router');
      await settleLiveStreams(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await settleLiveStreams(tester);

      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.widget<TextField>(_search).controller!.text, 'route');
    }, variant: _desktop);
  });
}
