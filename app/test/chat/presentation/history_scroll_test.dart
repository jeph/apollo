import 'package:apollo/appearance/presentation/ambient_animation.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/chat_widget_helpers.dart';

const _second = Duration(seconds: 1);

void main() {
  group('Conversation history', () {
    setUp(usePhoneSize);
    testWidgets('should restore suggestions and selection after a turn', (
      tester,
    ) async {
      final working = ValueNotifier(true);
      addTearDown(working.dispose);
      final commands = [
        SlashCommand(name: 'model', description: 'Change model'),
      ];
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.dark(),
          builder: withDraftScope,
          home: ValueListenableBuilder(
            valueListenable: working,
            builder: (context, active, _) => ConversationScreen(
              conversation: null,
              timeline: const [],
              slashCommands: commands,
              isWorking: active,
              now: DateTime.utc(2026),
              onOpenMenu: () {},
              onStartNewConversation: () {},
              onSubmitMessage: (_, {required attachments}) async => true,
            ),
          ),
        ),
      );
      final field = find.byType(TextField);
      await tester.showKeyboard(field);
      const draft = TextEditingValue(
        text: '/mod',
        selection: TextSelection(baseOffset: 1, extentOffset: 3),
      );
      tester.testTextInput.updateEditingValue(draft);
      await tester.pump();
      expect(find.text('/model'), findsNothing);
      working.value = false;
      await tester.pump();
      expect(find.text('/model'), findsOneWidget);
      expect(tester.widget<TextField>(field).controller!.value, draft);
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    });
    testWidgets('should pause the cached Thinking label outside the viewport', (
      tester,
    ) async {
      await tester.pumpWidget(
        AmbientScope(
          child: MaterialApp(
            theme: ApolloTheme.dark(),
            builder: withDraftScope,
            home: ConversationScreen(
              conversation: null,
              timeline: [
                for (var id = 1; id <= 30; id++)
                  PersistedMessageEntry(
                    ChatMessage(
                      localId: id,
                      conversationId: 'history',
                      role: ChatMessageRole.user,
                      content: 'Question $id',
                      createdAt: DateTime.utc(2026),
                    ),
                  ),
              ],
              isWorking: true,
              now: DateTime.utc(2026),
              onOpenMenu: () {},
              onStartNewConversation: () {},
              onSubmitMessage: (_, {required attachments}) async => true,
            ),
          ),
        ),
      );
      final label = find.text('Thinking', skipOffstage: false);
      await tester.pump(_second);
      expect(label.hitTestable(), findsOneWidget);
      expect(await countFrames(tester, _second), inInclusiveRange(8, 13));
      final position = Scrollable.of(tester.element(label)).position
        ..jumpTo(120);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(label, findsOneWidget);
      expect(label.hitTestable(), findsNothing);
      expect(await countFrames(tester, _second), 0);
      position.jumpTo(0);
      await tester.pump();
      await tester.pump();
      expect(label.hitTestable(), findsOneWidget);
      expect(await countFrames(tester, _second), inInclusiveRange(8, 13));
    });

    for (final overlay in [false, true]) {
      testWidgets('should hold visible text on every streamed frame in the '
          '${overlay ? 'bubble' : 'main chat'}', (tester) async {
        final stream = ValueNotifier('Opening paragraph');
        addTearDown(stream.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: ApolloTheme.dark(),
            builder: withDraftScope,
            home: Scaffold(
              body: ConversationScreen(
                conversation: null,
                timeline: [
                  for (var id = 1; id <= 30; id++)
                    PersistedMessageEntry(
                      ChatMessage(
                        localId: id,
                        conversationId: 'history',
                        role: ChatMessageRole.user,
                        content: 'Question $id',
                        createdAt: DateTime.utc(2026),
                      ),
                    ),
                ],
                streamingText: stream,
                isWorking: true,
                now: DateTime.utc(2026),
                onOpenMenu: overlay ? null : () {},
                onStartNewConversation: () {},
                onSubmitMessage: (_, {required attachments}) async => true,
              ),
            ),
          ),
        );
        await tester.drag(find.byType(CustomScrollView), const Offset(0, 180));
        await tester.pumpAndSettle();
        final question = find.text('Question 25').hitTestable();
        final before = tester.getTopLeft(question);

        for (final chunk in ['One more line', 'Long paragraph\n\n' * 40]) {
          stream.value += '\n\n$chunk';
          await tester.pump();
          expect(tester.getTopLeft(question), before);
        }
      });
    }

    testWidgets('should resume following a long reply on reaching the bottom', (
      tester,
    ) async {
      final stream = ValueNotifier('${'Paragraph\n\n' * 30}Latest');
      addTearDown(stream.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.dark(),
          builder: withDraftScope,
          home: ConversationScreen(
            conversation: null,
            timeline: const [],
            streamingText: stream,
            isWorking: true,
            now: DateTime.utc(2026),
            onOpenMenu: () {},
            onStartNewConversation: () {},
            onSubmitMessage: (_, {required attachments}) async => true,
          ),
        ),
      );
      final reply = find.byKey(const ValueKey('streaming-reply'));
      final bottom = tester.getBottomLeft(reply);
      stream.value += '\n\nNext';
      await tester.pump();
      expect(tester.getBottomLeft(reply), bottom);

      final history = find.byType(CustomScrollView);
      await tester.drag(history, const Offset(0, 300));
      await tester.pumpAndSettle();
      final top = tester.getTopLeft(reply);
      stream.value += '\n\nMore text';
      await tester.pump();
      expect(tester.getTopLeft(reply), top);

      stream.value += '\n\nEnd';
      await tester.drag(history, const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(reply), bottom);
      expect(find.text('End', findRichText: true).hitTestable(), findsWidgets);
    });

    testWidgets(
      'should keep the reading position and draft while a reply grows',
      (tester) async {
        final time = DateTime(2026, 12, 12);
        final timeline = [
          for (var id = 1; id <= 60; id++)
            PersistedMessageEntry(
              ChatMessage(
                localId: id,
                conversationId: 'history',
                role: ChatMessageRole.user,
                content: 'Question $id',
                createdAt: time,
              ),
            ),
        ];
        final stream = ValueNotifier('First');
        addTearDown(stream.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: ApolloTheme.dark(),
            builder: withDraftScope,
            home: ConversationScreen(
              conversation: Conversation(id: 'history', updatedAt: time),
              timeline: timeline,
              streamingText: stream,
              isWorking: true,
              now: time,
              onOpenMenu: () {},
              onStartNewConversation: () {},
              onSubmitMessage: (_, {required attachments}) async => true,
            ),
          ),
        );
        await tester.pump();
        final field = find.byType(TextField);
        await tester.enterText(field, 'another question');
        await tester.pump();
        await tester.drag(find.byType(CustomScrollView), const Offset(0, 240));
        await tester.pumpAndSettle();
        final anchor = find.text('Question 52').first;
        final before = tester.getTopLeft(anchor);
        stream.value = 'First\n\nSecond\n\nThird';
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(anchor), before);
        final jump = find.byTooltip('Jump to bottom');
        await tester.tap(jump);
        await tester.pumpAndSettle();
        expect(jump, findsNothing);
        expect(
          find.text('Third', findRichText: true).hitTestable(),
          findsWidgets,
        );
        expect(
          tester.widget<TextField>(field).controller!.text,
          'another question',
        );
        expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      },
    );
  });

  group('Ambient activity animations', () {
    setUp(usePhoneSize);

    testWidgets(
      'should stop breathing animation while waiting on a user prompt',
      (tester) async {
        final prompt = ChatActivePrompt(
          promptId: 'prompt-1',
          conversationId: 'history',
          kind: ChatPromptKind.question,
          timestamp: DateTime.utc(2026),
          question: ChatQuestionPrompt(
            question: 'Proceed?',
            choices: const [ChatPromptChoice(label: 'Yes')],
          ),
        );
        final liveSteps = [
          const ActivityStep(
            stepId: 'tool-1',
            kind: ActivityStepKind.tool,
            status: ActivityStepStatus.running,
            toolName: 'web_search',
          ),
        ];
        final activePrompt = ValueNotifier<ChatActivePrompt?>(prompt);
        addTearDown(() {
          activePrompt.dispose();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        });
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );

        await tester.pumpWidget(
          AmbientScope(
            child: MaterialApp(
              theme: ApolloTheme.dark(),
              builder: withDraftScope,
              home: ValueListenableBuilder(
                valueListenable: activePrompt,
                builder: (context, currentPrompt, _) => ConversationScreen(
                  conversation: null,
                  timeline: const [],
                  isWorking: true,
                  now: DateTime.utc(2026),
                  liveActivitySteps: AlwaysStoppedAnimation(liveSteps),
                  activePrompt: currentPrompt,
                  onOpenMenu: () {},
                  onStartNewConversation: () {},
                  onSubmitMessage: (_, {required attachments}) async => true,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 500));
        expect(await countFrames(tester, _second), 0);

        activePrompt.value = null;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(await countFrames(tester, _second), inInclusiveRange(8, 13));

        activePrompt.value = prompt;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(await countFrames(tester, _second), 0);
        expect(
          tester
              .widgetList<FadeTransition>(
                find.ancestor(
                  of: find.text('Waiting for your answer'),
                  matching: find.byType(FadeTransition),
                ),
              )
              .map((fade) => fade.opacity.value),
          everyElement(1),
        );
      },
    );

    testWidgets(
      'should pause ambient tickers when inactive while still updating '
      'streaming text',
      (tester) async {
        final liveSteps = [
          const ActivityStep(
            stepId: 'tool-1',
            kind: ActivityStepKind.tool,
            status: ActivityStepStatus.running,
            toolName: 'web_search',
          ),
        ];
        final stream = ValueNotifier('Initial');
        addTearDown(() {
          stream.dispose();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        });
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );

        await tester.pumpWidget(
          AmbientScope(
            child: MaterialApp(
              theme: ApolloTheme.dark(),
              builder: withDraftScope,
              home: ConversationScreen(
                conversation: null,
                timeline: const [],
                isWorking: true,
                now: DateTime.utc(2026),
                liveActivitySteps: AlwaysStoppedAnimation(liveSteps),
                streamingText: stream,
                onOpenMenu: () {},
                onStartNewConversation: () {},
                onSubmitMessage: (_, {required attachments}) async => true,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 500));
        expect(await countFrames(tester, _second), inInclusiveRange(8, 13));

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(await countFrames(tester, _second), 0);

        stream.value = 'Initial updated while inactive';
        await tester.pump();
        expect(
          find.text('Initial updated while inactive', findRichText: true),
          findsOneWidget,
        );

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(await countFrames(tester, _second), inInclusiveRange(8, 13));
      },
    );
  });
}
