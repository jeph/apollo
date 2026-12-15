import 'dart:ui' show PointerDeviceKind;

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/chat_shell.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:apollo/settings/presentation/settings_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/appearance_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/pairing_fakes.dart';

const _desktop = TargetPlatformVariant({
  TargetPlatform.macOS,
  TargetPlatform.windows,
});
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
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ApolloTheme.dark(),
      home: Scaffold(
        body: ChatComposer(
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
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Transcript selection', () {
    String? copied;

    Future<void> showTranscript(
      WidgetTester tester,
      List<String> replies,
    ) async {
      copied = null;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<Object?, Object?>;
            copied = args['text'] as String?;
          }
          return null;
        },
      );
      final time = DateTime(2026, 12, 12);
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.dark(),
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
      await _chord(
        tester,
        Theme.of(tester.element(_input)).platform == TargetPlatform.macOS
            ? LogicalKeyboardKey.metaLeft
            : LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyC,
      );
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

        expect(copied, 'First step\nCafé 日本語\nprint(42);\nDone');
      },
    );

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

      expect(copied, 'Ready');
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

        expect(copied, 'Show me\nFirst step\nSecond step\nprint(42);\nDone');
      },
      variant: _desktop,
    );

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

        expect(copied?.trimRight(), ['Show me', ...replies].join('\n'));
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
      await _chord(
        tester,
        Theme.of(tester.element(_input)).platform == TargetPlatform.macOS
            ? LogicalKeyboardKey.metaLeft
            : LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.enter,
      );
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
              home: ConversationScreen(
                conversation: null,
                timeline: const [],
                isWorking: false,
                activePrompt: prompt,
                onOpenMenu: () {},
                onStartNewConversation: () {},
                onSubmitMessage: (text, {required attachments}) async {
                  actions.add(text);
                  return true;
                },
                onRespondToPrompt: (_) async {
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
            kind: ChatPromptKind.approval,
            timestamp: DateTime.utc(2026, 12, 10),
            approval: ChatApprovalPrompt(
              command: 'ls',
              actions: const [
                ChatApprovalAction(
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

    testWidgets('should keep hardware Enter from submitting a mobile draft', (
      tester,
    ) async {
      final sent = <String>[];
      await _pumpComposer(tester, sent);
      await tester.enterText(_input, 'Keep writing');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(sent, isEmpty);
    });
  });

  group('Desktop chat shortcuts', () {
    late TestChatStack stack;
    setUp(() async {
      stack = await TestChatStack.open();
    });
    tearDown(() => stack.dispose());

    Future<void> launch(WidgetTester tester, double width) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = Size(width, 700);
      addTearDown(tester.view.reset);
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
    }

    testWidgets(
      'should paste immediately after opening a new chat from a focused draft',
      (tester) async {
        await launch(tester, 1100);
        await tester.enterText(_input, 'Keep my draft');
        final modifier =
            Theme.of(tester.element(_input)).platform == TargetPlatform.macOS
            ? LogicalKeyboardKey.metaLeft
            : LogicalKeyboardKey.controlLeft;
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

        await _chord(tester, modifier, LogicalKeyboardKey.keyN);
        await _chord(tester, modifier, LogicalKeyboardKey.keyV);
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
        LogicalKeyboardKey.keyK,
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
        LogicalKeyboardKey.keyK,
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
        LogicalKeyboardKey.keyN,
      );
      expect(tester.widget<TextField>(_input).focusNode!.hasFocus, isTrue);
      expect(tester.widget<TextField>(_input).controller!.text, isEmpty);
      await tester.binding.handlePopRoute();
      await settleLiveStreams(tester);
      expect(find.text('Existing idea'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });
}
