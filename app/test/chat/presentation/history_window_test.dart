import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/markdown/apollo_markdown_body.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/chat_widget_helpers.dart';

const _frame = Duration(milliseconds: 16);
const _platforms = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
  TargetPlatform.macOS,
});

typedef _Window = ({
  int first,
  int last,
  bool reachesNewest,
  bool isLoading,
  MessageFocus? focus,
});

_Window _window({
  int first = 101,
  int last = 150,
  bool reachesNewest = false,
  bool isLoading = false,
  MessageFocus? focus,
}) => (
  first: first,
  last: last,
  reachesNewest: reachesNewest,
  isLoading: isLoading,
  focus: focus,
);

int _variedLines(int id) => id % 11 == 0 ? 40 : 1 + id * 7 % 9;

final _failedTurn = FailedTurnState(
  conversationId: 'history',
  failedAt: DateTime.utc(2026),
);

int _oneLine(int id) => 1;

Future<ValueNotifier<_Window>> _open(
  WidgetTester tester, {
  _Window? window,
  double at = 0,
  int Function(int id) lines = _variedLines,
  Future<void> Function(ValueNotifier<_Window> shown)? onLoadNewer,
  Future<void> Function(ValueNotifier<_Window> shown)? onJumpToNewest,
  ValueChanged<bool>? onBottomChanged,
  InboxCard? inboxCard,
  ValueListenable<String>? reply,
  FailedTurnState? failedTurn,
  PageStorageBucket? storage,
}) async {
  final shown = ValueNotifier(window ?? _window());
  addTearDown(shown.dispose);
  final screen = ValueListenableBuilder(
    valueListenable: shown,
    builder: (context, window, _) => ConversationScreen(
      conversation: null,
      timeline: [
        for (var id = window.first; id <= window.last; id++)
          PersistedMessageEntry(
            ChatMessage(
              localId: id,
              serverMessageId: id,
              conversationId: 'history',
              role: ChatMessageRole.values[id % 2],
              content: List.generate(
                lines(id),
                (line) => 'Message $id.${line + 1}.',
              ).join('\n\n'),
              createdAt: DateTime.utc(2026).add(Duration(hours: id)),
            ),
          ),
      ],
      inboxCard: inboxCard,
      focus: window.focus,
      reachesNewest: window.reachesNewest,
      isLoadingNewerHistory: window.isLoading,
      onLoadNewerHistory: onLoadNewer == null ? null : () => onLoadNewer(shown),
      onJumpToNewest: () async => await onJumpToNewest?.call(shown),
      onBottomChanged: onBottomChanged,
      streamingText: reply,
      isWorking: reply != null,
      failedTurn: failedTurn,
      onOpenMenu: () {},
      onStartNewConversation: () {},
      onSubmitMessage: (_, {required attachments}) async => true,
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: ApolloTheme.dark(),
      builder: withDraftScope,
      home: PageStorage(bucket: storage ?? PageStorageBucket(), child: screen),
    ),
  );
  await tester.pump();
  if (at > 0) _position(tester).jumpTo(at);
  await tester.pump(const Duration(seconds: 1));
  return shown;
}

final Finder _history = find.byType(CustomScrollView);
final Finder _jumpButton = find.byTooltip('Jump to bottom');

ScrollPosition _position(WidgetTester tester) =>
    Scrollable.of(tester.element(find.byType(SliverPadding))).position;

Map<String, double> _textOnScreen(WidgetTester tester) {
  final viewport = tester.getRect(_history);
  final tops = <String, double>{};
  void visit(RenderObject object) {
    object.visitChildren(visit);
    final text = switch (object) {
      RenderParagraph(:final text) => text.toPlainText(),
      RenderEditable(:final text?) => text.toPlainText(),
      _ => '',
    };
    if (!text.startsWith('Message ')) return;
    final box = object as RenderBox;
    final bounds = box.localToGlobal(Offset.zero) & box.size;
    if (bounds.hasNaN) return;
    if (bounds.overlaps(viewport)) tops[text.split('\n').first] = bounds.top;
  }

  visit(tester.renderObject(_history));
  return tops;
}

Future<void> _scrollDown(WidgetTester tester, double distance) async {
  await tester.drag(_history, Offset(0, -distance));
  await tester.pumpAndSettle();
}

Future<TestGesture> _pullUp(WidgetTester tester, double distance) async {
  final finger = await tester.startGesture(tester.getCenter(_history));
  for (var move = 0; move < 20; move++) {
    await finger.moveBy(Offset(0, -distance / 20));
    await tester.pump(_frame);
  }
  return finger;
}

void _expectSameTops(Map<String, double> actual, Map<String, double> expected) {
  expect(expected, isNotEmpty);
  for (final MapEntry(key: line, value: top) in expected.entries) {
    expect(actual[line], moreOrLessEquals(top, epsilon: 1e-6), reason: line);
  }
}

Future<void> _expectStill(WidgetTester tester, Map<String, double> tops) async {
  await tester.pump();
  for (var frame = 0; frame < 12; frame++) {
    _expectSameTops(_textOnScreen(tester), tops);
    await tester.pump(_frame);
  }
}

void main() {
  group('A history window that stops short of the newest message', () {
    setUp(usePhoneSize);

    for (final (place, offset) in [('at the end', 0.0), ('partway', 700.0)]) {
      testWidgets('should hold the text still when pages and then a live reply '
          'arrive below a reader $place', (tester) async {
        final reply = ValueNotifier('Live reply\n\n' * 30);
        addTearDown(reply.dispose);
        final window = await _open(tester, at: offset, reply: reply);
        final before = _textOnScreen(tester);

        window.value = _window(last: 200);
        await _expectStill(tester, before);
        window.value = _window(last: 213, reachesNewest: true);
        await _expectStill(tester, before);
        reply.value += 'More of the reply\n\n' * 10;
        await _expectStill(tester, before);
      }, variant: _platforms);
    }

    for (final reachesNewest in [false, true]) {
      final update = reachesNewest ? 'the newest messages' : 'a page';

      testWidgets('should not disturb a fling when $update arrive below it', (
        tester,
      ) async {
        const addedAt = 8;
        Future<List<double>> fling({required bool addPage}) async {
          final window = await _open(tester, at: 3000);
          await tester.fling(_history, const Offset(0, -200), 1500);
          final tops = <double>[];
          for (var frame = 0; frame < 40; frame++) {
            if (addPage && frame == addedAt) {
              window.value = _window(last: 200, reachesNewest: reachesNewest);
            }
            await tester.pump(_frame);
            tops.add(_textOnScreen(tester)['Message 143.8.']!);
          }
          await tester.pumpWidget(const SizedBox());
          return tops;
        }

        final undisturbed = await fling(addPage: false);
        final extended = await fling(addPage: true);

        expect(extended[addedAt], moreOrLessEquals(undisturbed[addedAt]));
        for (var frame = addedAt + 1; frame < 40; frame++) {
          final moved = undisturbed[frame] - undisturbed[frame - 1];
          expect(
            extended[frame] - extended[frame - 1],
            moreOrLessEquals(moved, epsilon: 0.6),
          );
        }
      }, variant: _platforms);

      testWidgets('should hold the text under a finger pulling past the end '
          'when $update arrive', (tester) async {
        final window = await _open(tester);
        final finger = await _pullUp(tester, 120);
        final before = _textOnScreen(tester);

        window.value = _window(last: 200, reachesNewest: reachesNewest);
        await _expectStill(tester, before);
        await finger.up();
      }, variant: _platforms);
    }

    for (final (size, last) in [('fits below', 104), ('overflows', 153)]) {
      testWidgets('should hold a short window at the top of the screen when '
          'the added page $size', (tester) async {
        final window = await _open(
          tester,
          window: _window(last: 103),
          lines: _oneLine,
        );
        final before = _textOnScreen(tester);

        window.value = _window(last: last);
        await _expectStill(tester, before);
      });
    }

    testWidgets('should hold the text of a card taller than the screen', (
      tester,
    ) async {
      final card = InboxCard(
        cardId: 1,
        title: 'Digest',
        content: [for (var i = 0; i < 90; i++) 'Message 0.$i.'].join('\n\n'),
        createdAt: DateTime.utc(2026),
        isRead: true,
        conversationId: 'history',
      );
      final window = await _open(tester, at: 90000, inboxCard: card);
      await tester.pumpAndSettle();
      final before = _textOnScreen(tester);
      expect(before.keys, everyElement(startsWith('Message 0.')));

      window.value = _window(last: 200);
      await _expectStill(tester, before);
    });

    testWidgets('should hold the text still when a selected message is kept '
        'above the reader', (tester) async {
      final window = await _open(tester, at: 4000);
      final selected = tester.getCenter(
        find.textContaining('Message 138.1.').first,
      );
      for (var tap = 0; tap < 2; tap++) {
        await tester.tapAt(selected, kind: PointerDeviceKind.mouse);
        await tester.pump(kDoubleTapMinTime);
      }
      _position(tester).jumpTo(0);
      await tester.pumpAndSettle();
      final before = _textOnScreen(tester);

      window.value = _window(last: 153);
      await _expectStill(tester, before);
    }, variant: _platforms);

    testWidgets('should build about a page of rows however far away the reader '
        'is', (tester) async {
      final window = await _open(
        tester,
        window: _window(first: 1, last: 400),
        at: 40000,
      );
      final before = _textOnScreen(tester);
      var builtReplies = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget is ApolloMarkdownBody) builtReplies++;
      };

      window.value = _window(first: 1, last: 450);
      await tester.pump();
      debugOnRebuildDirtyWidget = null;

      expect(builtReplies, inInclusiveRange(25, 40));
      await _expectStill(tester, before);
    });

    testWidgets('should stop a scroll animation rather than let it leave the '
        'text being read', (tester) async {
      final window = await _open(tester, at: 500);
      unawaited(
        _position(tester)
            .animateTo(0, duration: _frame * 10, curve: Curves.linear),
      );
      await tester.pump();
      await tester.pump(_frame * 5);

      window.value = _window(last: 200);
      await tester.pump();
      expect(_textOnScreen(tester), contains('Message 149.1.'));
      await _expectStill(tester, _textOnScreen(tester));
    });

    testWidgets('should load one page at a time as the reader nears its end', (
      tester,
    ) async {
      final loads = <Completer<void>>[];
      final window = await _open(
        tester,
        at: 600,
        onLoadNewer: (_) {
          loads.add(Completer());
          return loads.last.future;
        },
      );
      await _scrollDown(tester, 300);
      expect(loads, isEmpty);
      await _scrollDown(tester, 250);
      await _scrollDown(tester, 20);
      expect(loads, hasLength(1));

      final spinner = find.byKey(const ValueKey('loading-newer-history'));
      window.value = _window(isLoading: true);
      await tester.pump();
      final button = tester.getRect(_jumpButton);
      expect(tester.getRect(spinner).overlaps(button), isFalse);

      window.value = _window(last: 200);
      loads.last.complete();
      await tester.pumpAndSettle();
      expect(spinner, findsNothing);
      expect(loads, hasLength(1));

      _position(tester).jumpTo(200);
      await _scrollDown(tester, 150);
      expect(loads, hasLength(2));
    });

    testWidgets('should try a failed load again only on another scroll', (
      tester,
    ) async {
      var loads = 0;
      await _open(
        tester,
        at: 300,
        onLoadNewer: (shown) async {
          loads++;
          shown.value = _window(isLoading: true);
          await Future<void>.delayed(_frame);
          shown.value = _window();
        },
      );

      final finger = await _pullUp(tester, 280);
      await finger.up();
      await tester.pumpAndSettle();
      expect(loads, 1);

      await _scrollDown(tester, 30);
      expect(loads, 2);
    });

    testWidgets('should fill the screen by itself, stop when a load fails and '
        'try again when pulled', (tester) async {
      var loads = 0;
      await _open(
        tester,
        window: _window(last: 102),
        lines: _oneLine,
        onLoadNewer: (shown) async {
          loads++;
          if (loads == 3) return;
          final added = loads < 3 ? 2 : 50;
          shown.value = _window(last: shown.value.last + added);
        },
      );
      await tester.pumpAndSettle();
      expect(loads, 3);
      expect(_textOnScreen(tester), hasLength(6));

      await _scrollDown(tester, 60);
      expect(loads, 4);
    }, variant: _platforms);

    testWidgets('should count as the bottom only once it reaches the newest '
        'message, without a scroll', (tester) async {
      final reports = <bool>[];
      final window = await _open(tester, onBottomChanged: reports.add);
      final before = _textOnScreen(tester);
      expect(reports, [false]);
      expect(_jumpButton, findsOneWidget);

      window.value = _window(reachesNewest: true);
      await _expectStill(tester, before);
      expect(reports, [false, true]);
      expect(_jumpButton, findsNothing);
    });

    for (final (kind, first) in [('separate', 901), ('overlapping', 141)]) {
      testWidgets('should jump to the bottom of the $kind newest page once it '
          'has loaded', (tester) async {
        final newest = Completer<void>();
        await _open(
          tester,
          at: 900,
          onJumpToNewest: (shown) async {
            await newest.future;
            shown.value = _window(
              first: first,
              last: first + 49,
              reachesNewest: true,
            );
          },
        );
        final before = _textOnScreen(tester);

        await tester.tap(_jumpButton);
        await _expectStill(tester, before);

        newest.complete();
        await tester.pumpAndSettle();
        expect(_position(tester).pixels, 0);
        expect(_textOnScreen(tester), contains('Message ${first + 49}.1.'));
        expect(_jumpButton, findsNothing);
      });
    }

    for (final loadedInTime in [false, true]) {
      testWidgets('should not leave a message opened '
          '${loadedInTime ? 'just as' : 'before'} an earlier jump '
          'loads', (tester) async {
        final jumps = <Completer<void>>[];
        final window = await _open(
          tester,
          onJumpToNewest: (_) {
            jumps.add(Completer());
            return jumps.last.future;
          },
        );
        await tester.tap(_jumpButton);
        await tester.pump();
        if (loadedInTime) jumps.first.complete();
        await tester.idle();

        window.value = _window(focus: MessageFocus(130));
        await tester.pumpAndSettle();
        final opened = _textOnScreen(tester);
        expect(opened, contains('Message 130.1.'));
        await tester.tap(_jumpButton);
        await tester.pump();
        if (!loadedInTime) jumps.first.complete();
        await _expectStill(tester, opened);

        jumps.last.complete();
        await tester.pumpAndSettle();
        expect(_position(tester).pixels, 0);
      });
    }

    for (final (row, reply, failedTurn) in [
      ('Live reply', ValueNotifier('Live reply'), null),
      ('Try again', null, _failedTurn),
    ]) {
      testWidgets(
        'should show "$row" only once it reaches the newest message',
        (tester) async {
          final window = await _open(
            tester,
            reply: reply,
            failedTurn: failedTurn,
          );
          final live = find.text(row, findRichText: true, skipOffstage: false);
          expect(live, findsNothing);
          expect(find.text('Thinking', skipOffstage: false), findsNothing);

          window.value = _window(reachesNewest: true);
          await tester.pump();
          expect(live, findsWidgets);
        },
      );
    }

    testWidgets('should reopen at the newest message after being left', (
      tester,
    ) async {
      final storage = PageStorageBucket();
      Future<double> openThenScrollBack({required bool reachesNewest}) async {
        final window = _window(reachesNewest: reachesNewest);
        await _open(tester, window: window, storage: storage);
        final opened = _position(tester).pixels;
        await _scrollDown(tester, -900);
        await tester.pumpWidget(const SizedBox());
        return opened;
      }

      expect(await openThenScrollBack(reachesNewest: true), 0);
      expect(await openThenScrollBack(reachesNewest: true), greaterThan(0));
      await openThenScrollBack(reachesNewest: false);
      expect(await openThenScrollBack(reachesNewest: true), 0);
    });
  });
}
