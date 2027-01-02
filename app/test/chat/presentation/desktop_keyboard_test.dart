import 'dart:math' as math;
import 'dart:ui' show KeyData, KeyEventType, PointerDeviceKind;

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/voice_playback.dart';
import 'package:apollo/chat/domain/voice_recorder.dart';
import 'package:apollo/chat/presentation/attachments/attachment_scope.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:apollo/settings/presentation/settings_screen.dart';
import 'package:apollo/shared/keyboard.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';

const _desktop = TargetPlatformVariant({
  TargetPlatform.macOS,
  TargetPlatform.windows,
});
const _mobile = TargetPlatformVariant({
  TargetPlatform.iOS,
  TargetPlatform.android,
});
final _everywhere = TargetPlatformVariant({
  ..._desktop.values,
  ..._mobile.values,
});

final class _CopiedText extends Fake implements AttachmentFiles {
  @override
  Future<List<OutgoingAttachment>?> paste(
    List<OutgoingAttachment> existing,
  ) async => null;
}

final class _Recorder extends Fake implements VoiceRecorder;

final class _Playback extends Fake implements VoicePlayback;

LogicalKeyboardKey get _modifier => switch (defaultTargetPlatform) {
  TargetPlatform.macOS || TargetPlatform.iOS => LogicalKeyboardKey.metaLeft,
  _ => LogicalKeyboardKey.controlLeft,
};
final Finder _input = find.byKey(const ValueKey('chat-composer-input'));
final Finder _list = find.byType(ConversationsScreen);
final Finder _search = find.descendant(
  of: _list,
  matching: find.byType(TextField),
);

Future<void> _chord(
  WidgetTester tester,
  LogicalKeyboardKey modifier,
  LogicalKeyboardKey key,
) async {
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
}

Future<void> _pumpComposer(
  WidgetTester tester,
  List<String> sent, {
  ChatConnectionSnapshot connection = const ChatConnectionSnapshot.connected(),
  bool working = false,
  ValueNotifier<bool>? physicalKeyboard,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ApolloTheme.dark(),
      builder: withDraftScope,
      home: Scaffold(
        body: PhysicalKeyboardScope(
          connected: physicalKeyboard,
          child: ChatComposer(
            connectionSnapshot: connection,
            isWorking: working,
            onStop: () async {},
            onSubmit: (text, {required attachments}) async {
              sent.add(text);
              return true;
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Transcript selection', () {
    late ValueGetter<String?> copied;

    Future<void> showTranscript(
      WidgetTester tester,
      List<String> replies,
    ) async {
      copied = recordClipboard(tester);
      final time = DateTime(2026, 12, 12);
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.dark(),
          builder: withDraftScope,
          home: ConversationScreen(
            conversation: null,
            timeline: [
              PersistedMessageEntry(
                ChatMessage(
                  localId: 1,
                  conversationId: 'selection',
                  role: ChatMessageRole.user,
                  content: 'Show me',
                  createdAt: time,
                ),
              ),
              for (final (index, reply) in replies.indexed)
                PersistedMessageEntry(
                  ChatMessage(
                    localId: index + 2,
                    conversationId: 'selection',
                    role: ChatMessageRole.assistant,
                    content: reply,
                    createdAt: time,
                  ),
                ),
            ],
            isWorking: false,
            now: DateTime.utc(2026, 12, 10),
            onOpenMenu: () {},
            onStartNewConversation: () {},
            onSubmitMessage: (_, {required attachments}) async => true,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> dragAndCopy(WidgetTester tester, Offset end) async {
      final start =
          tester.getTopLeft(find.text('Show me')) + const Offset(1, 8);
      final mouse = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveTo(start + const Offset(0, 12));
      await tester.pump();
      await mouse.moveTo(end);
      await tester.pumpAndSettle();
      await mouse.up();
      await tester.pumpAndSettle();
      await _chord(tester, _modifier, LogicalKeyboardKey.keyC);
    }

    testWidgets(
      'should select only one reply and preserve paragraphs and code on copy',
      (tester) async {
        await showTranscript(tester, [
          'Earlier reply',
          'First **step**\n\nCafé 日本語\n\n```dart\nprint(42);\n```\n\nDone',
          'Later reply',
        ]);
        final first = find.text('First step', findRichText: true).first;
        await tester.longPressAt(
          tester.getTopLeft(first) + const Offset(8, 10),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Select all'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Copy').last);
        await tester.pumpAndSettle();

        expect(copied(), 'First step\nCafé 日本語\nprint(42);\nDone');
      },
    );

    Future<void> selectAllAndCopy(WidgetTester tester, String word) async {
      await tester.longPressAt(
        tester.getTopLeft(find.text(word)) + const Offset(8, 10),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select all'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy').last);
      await tester.pumpAndSettle();
    }

    testWidgets(
      'should copy a table with tabs between its cells and a line for each row',
      (tester) async {
        const reply =
            'Before\n\n| | Value | Note |\n| :-- | --: | --- |\n'
            '| **Café** 日本 | 1 | `ok` [menu](https://x.org) |\n'
            '| beta | | last |\n| only |\n\nAfter';
        await showTranscript(tester, [reply]);

        await selectAllAndCopy(tester, 'Before');

        expect(
          copied(),
          'Before\n'
          '\tValue\tNote\n'
          'Café 日本\t1\tok menu\n'
          'beta\t\tlast\n'
          'only\n'
          'After',
        );
      },
    );

    for (final (description, from, to, expected) in [
      ('part of one row', 'b1', 'c1', 'b1\tc1'),
      ('several rows', 'b1', 'b2', '\tb1\tc1\na2\tb2'),
      ('several rows upwards', 'b2', 'b1', '\tb1\tc1\na2\tb2'),
    ]) {
      testWidgets('should copy $description of a table with aligned columns', (
        tester,
      ) async {
        const reply =
            '| A | B | C |\n| --- | --- | --- |\n'
            '| a1 | b1 | c1 |\n| a2 | b2 | c2 |';
        await showTranscript(tester, [reply]);
        final first = tester.getRect(find.text(from));
        final last = tester.getRect(find.text(to));
        final upwards = last.top < first.top;
        final start = upwards ? first.centerRight : first.centerLeft;
        final end = upwards ? last.centerLeft : last.centerRight;

        final mouse = await tester.startGesture(
          start,
          kind: PointerDeviceKind.mouse,
        );
        await mouse.moveTo(Offset.lerp(start, end, 0.5)!);
        await tester.pump();
        await mouse.moveTo(end);
        await tester.pumpAndSettle();
        await mouse.up();
        await _chord(tester, _modifier, LogicalKeyboardKey.keyC);

        expect(copied(), expected);
      }, variant: _desktop);
    }

    testWidgets('should copy a single word from a table cell after a fling', (
      tester,
    ) async {
      await showTranscript(tester, [
        '| Clip | Status |\n| --- | --- |\n| Café | **Ready** now |',
        for (var i = 0; i < 40; i++) 'Update $i',
      ]);
      final history = find.byType(CustomScrollView);
      await tester.fling(history, const Offset(0, 400), 7000);
      await tester.pumpAndSettle();
      final cell = find.text('Ready now', findRichText: true).first;
      await tester.longPressAt(tester.getTopLeft(cell) + const Offset(8, 10));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();

      expect(copied(), 'Ready');
    });

    testWidgets(
      'should copy one drag across messages, paragraphs and code in order',
      (tester) async {
        await showTranscript(tester, [
          'First **step**\n\nSecond step\n\n```dart\nprint(42);\n```\n\nDone',
        ]);
        final end =
            tester.getBottomRight(find.text('Done')) - const Offset(1, 8);

        await dragAndCopy(tester, end);

        expect(copied(), 'Show me\nFirst step\nSecond step\nprint(42);\nDone');
      },
      variant: _desktop,
    );

    for (final (from, to) in [(3, 40), (12, 13), (13, 24), (25, 36), (40, 3)]) {
      testWidgets(
        'should copy exactly the dragged lines $from to $to of a tall code '
        'block',
        (tester) async {
          useWindowSize(const Size(1000, 1400));
          final lines = [
            for (var i = 1; i <= 45; i++)
              if (i == from || i == to)
                'line $i'
              else if (i > 2 && i % 12 < 2)
                ''
              else
                'line $i',
          ];
          await showTranscript(tester, ['```text\n${lines.join('\n')}\n```']);
          Offset lineAt(int number) =>
              tester.getTopLeft(find.textContaining('line 1\n')) +
              Offset(1, (number - 1) * 20 + 10);
          final last = math.max(from, to);

          final mouse = await tester.startGesture(
            lineAt(from) + Offset(from == last ? 90 : 0, 0),
            kind: PointerDeviceKind.mouse,
          );
          await mouse.moveBy(const Offset(0, 1));
          await tester.pump();
          await mouse.moveTo(lineAt(to) + Offset(to == last ? 90 : 0, 0));
          await tester.pumpAndSettle();
          await mouse.up();
          await _chord(tester, _modifier, LogicalKeyboardKey.keyC);

          expect(
            copied(),
            lines.sublist(math.min(from, to) - 1, last).join('\n'),
          );
        },
        variant: _desktop,
      );
    }

    testWidgets(
      'should keep the start of a selection when dragging past the viewport',
      (tester) async {
        final replies = List.generate(40, (index) => 'Step ${index + 1}');
        await showTranscript(tester, replies);
        final history = find.byType(CustomScrollView);
        await tester.drag(history, const Offset(0, 2600));
        await tester.pumpAndSettle();

        await dragAndCopy(
          tester,
          tester.getRect(history).bottomCenter + const Offset(0, 40),
        );

        expect(copied()?.trimRight(), ['Show me', ...replies].join('\n'));
      },
      variant: _desktop,
    );
  });

  group('Desktop composer', () {
    testWidgets('should center the hint and a single line with the controls', (
      tester,
    ) async {
      await _pumpComposer(tester, []);
      final center = tester.getCenter(find.byIcon(Icons.add_rounded)).dy;
      expect(
        tester.getCenter(find.text('Ask anything')).dy,
        closeTo(center, 1),
      );

      await tester.enterText(_input, 'What changed?');
      await tester.pumpAndSettle();

      expect(
        tester.getCenter(find.byType(EditableText)).dy,
        closeTo(center, 1),
      );
      expect(tester.getCenter(find.byTooltip('Send message')).dy, center);
    }, variant: _desktop);
  });

  group('Composer keyboard', () {
    testWidgets(
      'should replace the selection with a line break and send once',
      (tester) async {
        final sent = <String>[];
        await _pumpComposer(tester, sent);
        expect(tester.widget<TextField>(_input).focusNode!.hasFocus, isTrue);
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'Olá para 東京',
            selection: TextSelection(baseOffset: 9, extentOffset: 3),
          ),
        );
        await tester.pump();
        await _chord(
          tester,
          LogicalKeyboardKey.shiftLeft,
          LogicalKeyboardKey.enter,
        );
        expect(
          tester.widget<TextField>(_input).controller!.value,
          const TextEditingValue(
            text: 'Olá\n東京',
            selection: TextSelection.collapsed(offset: 4),
          ),
        );
        expect(sent, isEmpty);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        await tester.enterText(_input, 'Next draft');
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
        await tester.pump();

        expect(sent, ['Olá\n東京']);
        expect(find.text('Next draft'), findsOneWidget);
      },
      variant: _desktop,
    );

    testWidgets('should let the IME finish composition before sending', (
      tester,
    ) async {
      final sent = <String>[];
      await _pumpComposer(tester, sent);
      const composing = TextEditingValue(
        text: '東京',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      );
      tester.testTextInput.updateEditingValue(composing);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(sent, isEmpty);
      expect(tester.widget<TextField>(_input).controller!.value, composing);

      tester.testTextInput.updateEditingValue(
        composing.copyWith(composing: TextRange.empty),
      );
      await tester.sendKeyEvent(
        Theme.of(tester.element(_input)).platform == TargetPlatform.windows
            ? LogicalKeyboardKey.enter
            : LogicalKeyboardKey.numpadEnter,
        physicalKey: PhysicalKeyboardKey.numpadEnter,
      );
      await tester.pump();
      expect(sent, ['東京']);
      expect(tester.widget<TextField>(_input).controller!.text, isEmpty);
    }, variant: _desktop);

    testWidgets(
      'should keep an offline draft and send it on Enter while working',
      (tester) async {
        final sent = <String>[];
        await _pumpComposer(
          tester,
          sent,
          connection: ChatConnectionSnapshot(
            state: ChatGatewayConnectionState.connecting,
            unreachableReason: ChatUnreachableReason.relay,
          ),
        );
        await tester.enterText(_input, 'Hold this thought');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        expect(sent, isEmpty);
        expect(find.text('Hold this thought'), findsOneWidget);

        await _pumpComposer(tester, sent, working: true);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();

        expect(sent, ['Hold this thought']);
        expect(tester.widget<TextField>(_input).controller!.text, isEmpty);
      },
      variant: _desktop,
    );

    testWidgets('should send multiline text only on plain Enter while busy', (
      tester,
    ) async {
      final sent = <String>[];
      await _pumpComposer(tester, sent, working: true);
      await tester.enterText(_input, 'Use 東京');
      await _chord(
        tester,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.enter,
      );
      await _chord(tester, _modifier, LogicalKeyboardKey.enter);
      expect(sent, isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(sent, ['Use 東京\n']);
    }, variant: _desktop);

    testWidgets(
      'should not accept an approval or send a hidden draft on Enter',
      (tester) async {
        final actions = <String>[];
        Future<void> display(ChatActivePrompt? prompt) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: ApolloTheme.dark(),
              builder: withDraftScope,
              home: ConversationScreen(
                conversation: null,
                timeline: const [],
                isWorking: false,
                now: DateTime.utc(2026, 12, 10),
                activePrompt: prompt,
                onOpenMenu: () {},
                onStartNewConversation: () {},
                onSubmitMessage: (text, {required attachments}) async {
                  actions.add(text);
                  return true;
                },
                onRespondToPrompt: (_, _) async {
                  actions.add('approval');
                  return true;
                },
              ),
            ),
          );
          await tester.pump();
        }

        await display(null);
        await tester.enterText(_input, 'Draft');
        await display(
          ChatActivePrompt(
            conversationId: 'conv-1',
            promptId: 'approval:request',
            timestamp: DateTime.utc(2026, 12, 10),
            content: ChatApprovalPrompt(
              command: 'ls',
              actions: const [
                ChatPromptAction(
                  label: 'Allow Once',
                  choice: 'once',
                  style: ChatPromptActionStyle.primary,
                ),
              ],
            ),
          ),
        );
        expect(find.text('Allow Once'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await display(null);

        expect(actions, isEmpty);
        expect(find.text('Draft'), findsOneWidget);
      },
      variant: _desktop,
    );

    testWidgets(
      'should send a mobile draft on Enter and break the line on Shift+Enter',
      (tester) async {
        final sent = <String>[];
        await _pumpComposer(tester, sent);
        await tester.enterText(_input, 'Olá');

        await _chord(
          tester,
          LogicalKeyboardKey.shiftLeft,
          LogicalKeyboardKey.enter,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();

        expect(sent, ['Olá\n']);
      },
      variant: _mobile,
    );

    testWidgets(
      'should send on Enter while Android marks a word as composing',
      (tester) async {
        final sent = <String>[];
        await _pumpComposer(tester, sent);
        await tester.showKeyboard(_input);
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'See you',
            selection: TextSelection.collapsed(offset: 7),
            composing: TextRange(start: 4, end: 7),
          ),
        );
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();

        expect(sent, ['See you']);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'should let the keyboard app send while a keyboard is attached',
      (tester) async {
        final sent = <String>[];
        final attached = ValueNotifier(false);
        addTearDown(attached.dispose);
        await _pumpComposer(tester, sent, physicalKeyboard: attached);
        await tester.enterText(_input, 'Olá');
        final before = tester.testTextInput.setClientArgs!['inputAction'];

        attached.value = true;
        await tester.pump();
        final after = tester.testTextInput.setClientArgs!['inputAction'];
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pump();

        expect(
          (before, after),
          ('TextInputAction.newline', 'TextInputAction.send'),
        );
        expect(sent, ['Olá']);
        expect(tester.widget<TextField>(_input).focusNode!.hasFocus, isTrue);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets('should not send on Enter from an on-screen keyboard', (
      tester,
    ) async {
      const androidEnterKeyCode = 66;
      final sent = <String>[];
      await _pumpComposer(tester, sent);
      await tester.enterText(_input, 'Keep writing');

      for (final type in [KeyEventType.down, KeyEventType.up]) {
        tester.binding.platformDispatcher.onKeyData!(
          KeyData(
            timeStamp: Duration.zero,
            type: type,
            physical: LogicalKeyboardKey.androidPlane + androidEnterKeyCode,
            logical: LogicalKeyboardKey.enter.keyId,
            character: null,
            synthesized: false,
          ),
        );
      }
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.keyEvent.name,
        SystemChannels.keyEvent.codec.encodeMessage(const {
          'type': 'keydown',
          'keymap': 'android',
          'keyCode': androidEnterKeyCode,
        }),
        null,
      );
      await tester.pump();

      expect(sent, isEmpty);
      expect(find.text('Keep writing'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });

  group('Chat shortcuts', () {
    late TestChatStack stack;
    setUp(() async {
      stack = await TestChatStack.open();
    });

    Future<void> launch(WidgetTester tester, double width) async {
      useWindowSize(Size(width, 700));
      await tester.pumpWidget(buildChatShell(stack));
      await settleLiveStreams(tester);
    }

    testWidgets(
      'should paste immediately after opening a new chat from a focused draft',
      (tester) async {
        useWindowSize(const Size(1100, 700));
        await tester.pumpWidget(
          AttachmentScope(
            files: _CopiedText(),
            recorder: _Recorder(),
            playback: _Playback(),
            download: stack.controller.downloadAttachment,
            videos: VideoFiles(
              open: (_, _) => throw StateError('No video expected'),
              save: (_, _) => throw StateError('No video expected'),
              poster: (_) => null,
              remember: (_, _) => throw StateError('No video expected'),
              temporaryDirectory: () => throw StateError('No video expected'),
            ),
            openPdf: (_) => throw StateError('No PDF expected'),
            child: buildChatShell(stack),
          ),
        );
        await settleLiveStreams(tester);
        await tester.enterText(_input, 'Keep my draft');
        final messenger = tester.binding.defaultBinaryMessenger;
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.getData') {
            return {'text': 'Olá — 東京\nSecond line'};
          }
          return null;
        });

        await _chord(tester, _modifier, LogicalKeyboardKey.keyT);
        await _chord(tester, _modifier, LogicalKeyboardKey.keyV);
        expect(
          tester.widget<TextField>(_input).controller!.text,
          'Olá — 東京\nSecond line',
        );

        await tester.binding.handlePopRoute();
        await settleLiveStreams(tester);
        expect(find.text('Keep my draft'), findsOneWidget);
      },
      variant: _desktop,
    );

    testWidgets('should clear search then restore draft selection on Escape', (
      tester,
    ) async {
      await launch(tester, 1100);
      const draft = TextEditingValue(
        text: 'Book dinner',
        selection: TextSelection(baseOffset: 5, extentOffset: 11),
      );
      tester.testTextInput.updateEditingValue(draft);
      tester.view.physicalSize = const Size(700, 700);
      await tester.pumpAndSettle();
      final bounds = tester.getRect(_input);
      await _chord(
        tester,
        LogicalKeyboardKey.metaLeft,
        LogicalKeyboardKey.keyL,
      );
      expect(tester.getRect(_input), bounds);
      expect(tester.widget<TextField>(_search).focusNode!.hasFocus, isTrue);
      await tester.enterText(_search, 'Lunch');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_search).controller!.text, isEmpty);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_list, findsNothing);
      expect(tester.widget<TextField>(_input).focusNode!.hasFocus, isTrue);
      expect(tester.widget<TextField>(_input).controller!.value, draft);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('should dismiss Settings then start a chat from search', (
      tester,
    ) async {
      await launch(tester, 1040);
      await tester.enterText(_input, 'Existing idea');
      await _chord(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyL,
      );
      expect(tester.widget<TextField>(_search).focusNode!.hasFocus, isTrue);
      await _chord(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.comma,
      );
      expect(find.byType(SettingsScreen), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.text('Existing idea'), findsOneWidget);
      await _chord(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyT,
      );
      expect(tester.widget<TextField>(_input).focusNode!.hasFocus, isTrue);
      expect(tester.widget<TextField>(_input).controller!.text, isEmpty);
      await tester.binding.handlePopRoute();
      await settleLiveStreams(tester);
      expect(find.text('Existing idea'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    void syncChats(int count) {
      final now = stack.clock.now();
      stack.gatewayClient.syncedConversations = [
        for (var rank = 1; rank <= count; rank++)
          Conversation(
            id: 'chat-$rank',
            title: 'Chat $rank',
            updatedAt: now.subtract(Duration(minutes: rank)),
          ),
      ];
    }

    Future<void> press(
      WidgetTester tester,
      LogicalKeyboardKey key, {
      PhysicalKeyboardKey? physicalKey,
      bool shift = false,
    }) async {
      await tester.sendKeyDownEvent(_modifier);
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key, physicalKey: physicalKey);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(_modifier);
      await settleLiveStreams(tester);
    }

    Future<void> next(WidgetTester tester) => switch (defaultTargetPlatform) {
      TargetPlatform.macOS || TargetPlatform.iOS => press(
        tester,
        LogicalKeyboardKey.braceRight,
        physicalKey: PhysicalKeyboardKey.bracketRight,
        shift: true,
      ),
      _ => press(tester, LogicalKeyboardKey.tab),
    };

    Future<void> previous(WidgetTester tester) =>
        switch (defaultTargetPlatform) {
          TargetPlatform.macOS || TargetPlatform.iOS => press(
            tester,
            LogicalKeyboardKey.braceLeft,
            physicalKey: PhysicalKeyboardKey.bracketLeft,
            shift: true,
          ),
          _ => press(tester, LogicalKeyboardKey.tab, shift: true),
        };

    bool hasFocus(WidgetTester tester, Finder field) =>
        tester.widget<TextField>(field).focusNode!.hasFocus;

    String place(WidgetTester tester) {
      if (hasFocus(tester, _search)) return 'search';
      if (stack.controller.showingInbox) return 'inbox';
      final id = stack.controller.activeConversationId ?? 'new';
      return hasFocus(tester, _input) ? id : '$id without focus';
    }

    testWidgets(
      'should cycle through search, Inbox and chats and wrap at both ends',
      (tester) async {
        syncChats(2);
        await launch(tester, 1100);
        await press(tester, LogicalKeyboardKey.keyL);

        final forward = [place(tester)];
        for (var i = 0; i < 4; i++) {
          await next(tester);
          forward.add(place(tester));
        }
        final backward = <String>[];
        for (var i = 0; i < 4; i++) {
          await previous(tester);
          backward.add(place(tester));
        }

        expect(forward, ['search', 'inbox', 'chat-1', 'chat-2', 'search']);
        expect(backward, ['chat-2', 'chat-1', 'inbox', 'search']);
      },
      variant: _everywhere,
    );

    testWidgets(
      'should place a new chat between Inbox and the most recent chat',
      (tester) async {
        syncChats(2);
        await launch(tester, 1100);

        await press(tester, LogicalKeyboardKey.keyT);
        await next(tester);
        final after = place(tester);
        await press(tester, LogicalKeyboardKey.keyT);
        await previous(tester);

        expect((after, place(tester)), ('chat-1', 'inbox'));
      },
      variant: _everywhere,
    );

    testWidgets('should cycle between search and Inbox without any chats', (
      tester,
    ) async {
      await launch(tester, 1100);

      await next(tester);
      final first = place(tester);
      await next(tester);
      final second = place(tester);
      await previous(tester);

      expect((first, second, place(tester)), ('search', 'inbox', 'search'));
    }, variant: _everywhere);

    testWidgets(
      'should open chats by recency and Inbox by number, even from search',
      (tester) async {
        syncChats(10);
        await launch(tester, 1100);

        await press(tester, LogicalKeyboardKey.digit1);
        final first = place(tester);
        await press(tester, LogicalKeyboardKey.keyL);
        await tester.enterText(_search, 'Chat 3');
        await press(tester, LogicalKeyboardKey.digit9);
        final ninth = place(tester);
        await press(tester, LogicalKeyboardKey.digit0);

        expect((first, ninth, place(tester)), ('chat-1', 'chat-9', 'inbox'));
      },
      variant: _everywhere,
    );

    testWidgets('should stay put when a number has no chat', (tester) async {
      syncChats(2);
      await launch(tester, 1100);
      await press(tester, LogicalKeyboardKey.digit2);

      await press(tester, LogicalKeyboardKey.digit3);

      expect(place(tester), 'chat-2');
    }, variant: _everywhere);

    testWidgets('should select the existing query when search is reopened', (
      tester,
    ) async {
      await launch(tester, 1100);
      await press(tester, LogicalKeyboardKey.keyL);
      await tester.enterText(_search, 'Olá 東京');

      await press(tester, LogicalKeyboardKey.keyL);

      expect(place(tester), 'search');
      expect(
        tester.widget<TextField>(_search).controller!.selection,
        const TextSelection(baseOffset: 0, extentOffset: 6),
      );
    }, variant: _everywhere);

    testWidgets('should open a collapsed sidebar to search', (tester) async {
      await launch(tester, 1100);
      await press(tester, LogicalKeyboardKey.keyK);
      expect(_list, findsNothing);

      await press(tester, LogicalKeyboardKey.keyL);

      expect(place(tester), 'search');
    }, variant: _everywhere);

    testWidgets(
      'should keep typing in the draft while the wide sidebar toggles',
      (tester) async {
        await launch(tester, 1100);

        await press(tester, LogicalKeyboardKey.keyK);
        expect(_list, findsNothing);
        expect(hasFocus(tester, _input), isTrue);
        await press(tester, LogicalKeyboardKey.keyK);

        expect(_list, findsOneWidget);
        expect(hasFocus(tester, _input), isTrue);
      },
      variant: _everywhere,
    );

    testWidgets('should move focus with the sidebar when it covers the chat', (
      tester,
    ) async {
      await launch(tester, 700);

      await press(tester, LogicalKeyboardKey.keyK);
      expect(hasFocus(tester, _search), isTrue);
      await press(tester, LogicalKeyboardKey.keyK);

      expect(_list, findsNothing);
      expect(hasFocus(tester, _input), isTrue);
    }, variant: _desktop);

    testWidgets('should close Settings with the shortcut that opened it', (
      tester,
    ) async {
      await launch(tester, 1100);
      await press(tester, LogicalKeyboardKey.keyT);
      await press(tester, LogicalKeyboardKey.comma);
      expect(find.byType(SettingsScreen), findsOneWidget);

      await press(tester, LogicalKeyboardKey.comma);

      expect(find.byType(SettingsScreen), findsNothing);
      expect(hasFocus(tester, _input), isTrue);
    }, variant: _everywhere);

    testWidgets(
      'should start chats and search with the usual Ctrl keys',
      (tester) async {
        syncChats(1);
        await launch(tester, 1100);
        await press(tester, LogicalKeyboardKey.digit1);

        await press(tester, LogicalKeyboardKey.keyF);
        final searched = place(tester);
        await press(tester, LogicalKeyboardKey.keyN);

        expect((searched, place(tester)), ('search', 'new'));
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.windows,
        TargetPlatform.android,
      }),
    );

    testWidgets('should cycle through the full-screen list', (tester) async {
      syncChats(2);
      await launch(tester, 400);
      await press(tester, LogicalKeyboardKey.keyL);
      final places = <String>[];

      expect(hasFocus(tester, _search), isTrue);
      for (var i = 0; i < 3; i++) {
        await next(tester);
        expect(_list, findsNothing);
        places.add(
          stack.controller.showingInbox
              ? 'inbox'
              : '${stack.controller.activeConversationId}'
                    '${hasFocus(tester, _input) ? '' : ' without focus'}',
        );
      }
      await next(tester);

      expect(places, ['inbox', 'chat-1', 'chat-2']);
      expect(hasFocus(tester, _search), isTrue);
    }, variant: _mobile);

    testWidgets(
      'should return from the full-screen list to the draft on Escape',
      (tester) async {
        await launch(tester, 400);
        await tester.enterText(_input, 'Book dinner');
        await press(tester, LogicalKeyboardKey.keyK);
        await tester.enterText(_search, 'Lunch');
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(_search).controller!.text, isEmpty);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        expect(_list, findsNothing);
        expect(find.text('Book dinner'), findsOneWidget);
        expect(hasFocus(tester, _input), isTrue);
      },
      variant: _mobile,
    );

    testWidgets('should answer shortcuts after touch takes the focus away', (
      tester,
    ) async {
      syncChats(1);
      await launch(tester, 400);
      await tester.tap(find.byTooltip('Conversations'));
      await settleLiveStreams(tester);
      await tester.tap(find.text('Chat 1'));
      await settleLiveStreams(tester);
      expect(hasFocus(tester, _input), isFalse);

      await press(tester, LogicalKeyboardKey.keyT);

      expect(stack.controller.activeConversationId, isNull);
      expect(hasFocus(tester, _input), isTrue);
    }, variant: _mobile);

    testWidgets('should keep the on-screen keyboard down on touch', (
      tester,
    ) async {
      syncChats(1);
      await launch(tester, 1100);
      await press(tester, LogicalKeyboardKey.keyK);
      await press(tester, LogicalKeyboardKey.keyK);

      await tester.tap(find.text('Chat 1').first);
      await settleLiveStreams(tester);

      expect(stack.controller.activeConversationId, 'chat-1');
      expect(hasFocus(tester, _input), isFalse);
    }, variant: _mobile);
  });
}
