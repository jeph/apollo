import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/prompts/choice_picker_panel.dart';
import 'package:apollo/chat/presentation/prompts/prompt_panel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/chat_widget_helpers.dart';

Widget _wrapScreen(Widget child) {
  return MaterialApp(
    theme: ApolloTheme.dark(),
    builder: withDraftScope,
    home: Scaffold(body: child),
  );
}

void main() {
  group('SlashCommandAutocomplete and ChatComposer', () {
    final commands = <SlashCommand>[
      SlashCommand(
        name: 'model',
        description: 'Switch model (session-scoped; --global to persist)',
        argsHint: '[provider:]model',
      ),
      SlashCommand(
        name: 'moa',
        description: 'Run one prompt through Mixture of Agents',
      ),
      SlashCommand(
        name: 'reload',
        description: 'Reload MCP servers or skills',
        subcommands: const ['mcp', 'skills'],
      ),
    ];

    testWidgets(
      'should show filtered commands on slash input and insert tapped command',
      (tester) async {
        final submitted = <String>[];
        await tester.pumpWidget(
          _wrapScreen(
            Align(
              alignment: Alignment.bottomCenter,
              child: ChatComposer(
                placeholder: 'Ask a follow-up',
                slashCommands: commands,
                onSubmit: (text, {required attachments}) async {
                  submitted.add(text);
                  return true;
                },
              ),
            ),
          ),
        );

        await tester.enterText(find.byType(TextField), '/m');
        await tester.pump();

        expect(
          find.byKey(const ValueKey<String>('slash-command-autocomplete')),
          findsOneWidget,
        );
        expect(find.text('/model'), findsOneWidget);
        expect(find.text('/moa'), findsOneWidget);
        expect(find.text('/reload'), findsNothing);

        await tester.tap(
          find.byKey(const ValueKey<String>('slash-command-/model')),
        );
        await tester.pump();

        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.controller?.text, '/model ');
        expect(
          find.byKey(const ValueKey<String>('slash-command-autocomplete')),
          findsNothing,
        );

        await tester.tap(find.byTooltip('Send message'));
        await tester.pump();
        expect(submitted, ['/model ']);
      },
    );

    testWidgets(
      'should restore body text after removing an unmatched slash prefix',
      (tester) async {
        await tester.pumpWidget(
          _wrapScreen(
            ChatComposer(
              placeholder: 'Ask a follow-up',
              slashCommands: commands,
              onSubmit: (_, {required attachments}) async => true,
            ),
          ),
        );
        final field = find.byType(TextField);
        String? font() => tester.widget<TextField>(field).style?.fontFamily;
        final bodyFont = font();
        await tester.enterText(field, '/unknown');
        await tester.pump();
        expect(font(), isNot(bodyFont));

        await tester.enterText(field, 'unknown');
        await tester.pump();

        expect(font(), bodyFont);
      },
    );

    testWidgets(
      'should show subcommand suggestions when typing command with space',
      (tester) async {
        await tester.pumpWidget(
          _wrapScreen(
            Align(
              alignment: Alignment.bottomCenter,
              child: ChatComposer(
                placeholder: 'Ask a follow-up',
                slashCommands: commands,
                onSubmit: (_, {required attachments}) async => true,
              ),
            ),
          ),
        );

        await tester.enterText(find.byType(TextField), '/reload ');
        await tester.pump();

        expect(find.text('/reload mcp'), findsOneWidget);
        expect(find.text('/reload skills'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('slash-command-/reload mcp')),
        );
        await tester.pump();

        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.controller?.text, '/reload mcp');
      },
    );
  });

  group('ModelPickerPanel', () {
    final modelPrompt = ChatActivePrompt(
      promptId: 'model_picker:mp-1',
      conversationId: 'conv-1',
      kind: ChatPromptKind.modelPicker,
      timestamp: DateTime.utc(2026, 12, 12, 12),
      modelPicker: ChatModelPickerPrompt(
        currentModel: 'claude-sonnet-4.5',
        currentProvider: 'anthropic',
        currentProviderName: 'Anthropic',
        providers: [
          ChatModelPickerProvider(
            slug: 'anthropic',
            name: 'Anthropic',
            isCurrent: true,
            totalModels: 2,
            models: const [
              ChatModelPickerModel(
                modelId: 'claude-opus-4.5',
                label: 'claude-opus-4.5',
                usageBadge: '3×',
              ),
              ChatModelPickerModel(
                modelId: 'claude-sonnet-4.5',
                label: 'claude-sonnet-4.5',
                isCurrent: true,
              ),
            ],
          ),
          ChatModelPickerProvider(
            slug: 'openrouter',
            name: 'OpenRouter',
            totalModels: 48,
            models: const [
              ChatModelPickerModel(
                modelId: 'anthropic/claude-opus-4.5',
                label: 'anthropic/claude-opus-4.5',
              ),
            ],
          ),
        ],
      ),
    );

    Widget modelPanel(
      ChatActivePrompt prompt, {
      required bool isSubmitting,
      required List<ChatPromptResponse> responses,
    }) => _wrapScreen(
      PromptPanel(
        prompt: prompt,
        isSubmitting: isSubmitting,
        onRespond: (response) async {
          responses.add(response);
          return true;
        },
      ),
    );

    testWidgets(
      'should navigate providers to models, filter, and submit chosen model',
      (tester) async {
        final responses = <ChatPromptResponse>[];
        await tester.pumpWidget(
          _wrapScreen(
            Align(
              alignment: Alignment.bottomCenter,
              child: PromptPanel(
                prompt: modelPrompt,
                onRespond: (response) async {
                  responses.add(response);
                  return true;
                },
              ),
            ),
          ),
        );

        expect(find.text('Model'), findsOneWidget);
        expect(find.text('Anthropic'), findsOneWidget);
        expect(find.text('Current · 2 models'), findsOneWidget);
        expect(find.text('OpenRouter'), findsOneWidget);
        expect(find.text('48 models'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('model-provider-anthropic')),
        );
        await tester.pump();

        expect(find.text('Providers'), findsOneWidget);
        expect(find.text('claude-opus-4.5'), findsOneWidget);
        expect(find.text('claude-sonnet-4.5'), findsOneWidget);
        expect(find.text('Current'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('model-option-claude-opus-4.5')),
        );
        await tester.pump();

        expect(responses, const [
          ChatModelSelectionResponse(
            provider: 'anthropic',
            modelId: 'claude-opus-4.5',
          ),
        ]);
      },
    );

    testWidgets(
      'should search models across all providers from the provider step',
      (tester) async {
        final responses = <ChatPromptResponse>[];
        await tester.pumpWidget(
          _wrapScreen(
            Align(
              alignment: Alignment.bottomCenter,
              child: PromptPanel(
                prompt: modelPrompt,
                onRespond: (response) async {
                  responses.add(response);
                  return true;
                },
              ),
            ),
          ),
        );

        await tester.enterText(find.byType(TextField), 'opus');
        await tester.pump();

        expect(find.text('2 models in 2 providers'), findsOneWidget);
        expect(find.text('claude-opus-4.5'), findsOneWidget);
        expect(find.text('anthropic/claude-opus-4.5'), findsOneWidget);

        await tester.tap(
          find.byKey(
            const ValueKey<String>(
              'model-search-match-openrouter-anthropic/claude-opus-4.5',
            ),
          ),
        );
        await tester.pump();

        expect(responses, const [
          ChatModelSelectionResponse(
            provider: 'openrouter',
            modelId: 'anthropic/claude-opus-4.5',
          ),
        ]);
      },
    );

    testWidgets(
      'should keep long model names and badges readable on a narrow screen',
      (tester) async {
        const label = 'local/extended-context-reasoning-v2';
        const provider = 'Shared development workspace';
        final prompt = ChatActivePrompt(
          promptId: 'model_picker:shared',
          conversationId: 'conv-1',
          kind: ChatPromptKind.modelPicker,
          timestamp: DateTime.utc(2026, 12, 12),
          modelPicker: ChatModelPickerPrompt(
            providers: [
              ChatModelPickerProvider(
                name: provider,
                slug: 'shared',
                totalModels: 128,
                isCurrent: true,
                models: const [
                  ChatModelPickerModel(
                    modelId: label,
                    label: label,
                    usageBadge: '2×',
                  ),
                ],
              ),
            ],
          ),
        );
        final responses = <ChatPromptResponse>[];
        await tester.pumpWidget(
          _wrapScreen(
            MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(1.5),
              ),
              child: SizedBox(
                width: 320,
                child: PromptPanel(
                  prompt: prompt,
                  onRespond: (response) async {
                    responses.add(response);
                    return true;
                  },
                ),
              ),
            ),
          ),
        );
        expect(
          tester.getRect(find.text(provider)).bottom,
          lessThanOrEqualTo(
            tester.getRect(find.text('Current · 128 models')).top,
          ),
        );
        await tester.enterText(find.byType(TextField), 'local');
        await tester.pump();

        final model = find.text(label);
        final badge = find.text('$provider · 2×');
        expect(
          tester.getRect(model).bottom,
          lessThanOrEqualTo(tester.getRect(badge).top),
        );
        await tester.ensureVisible(model);
        await tester.pump();
        await tester.tap(model);
        expect(responses, const [
          ChatModelSelectionResponse(provider: 'shared', modelId: label),
        ]);
      },
    );

    testWidgets(
      'should center the model search text with its icon on every platform',
      (tester) async {
        await tester.pumpWidget(
          _wrapScreen(
            PromptPanel(prompt: modelPrompt, onRespond: (_) async => true),
          ),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('model-provider-anthropic')),
        );
        await tester.pump();

        expect(
          tester.getCenter(find.text('Search models')).dy,
          moreOrLessEquals(
            tester.getCenter(find.byIcon(Icons.search_rounded)).dy,
            epsilon: 0.5,
          ),
        );
      },
      variant: TargetPlatformVariant.all(),
    );

    testWidgets(
      'should ignore taps and the keyboard while a model is being sent',
      (tester) async {
        final responses = <ChatPromptResponse>[];
        final prompt = ChatActivePrompt(
          promptId: 'model_picker:custom',
          conversationId: 'conv-1',
          kind: ChatPromptKind.modelPicker,
          timestamp: DateTime.utc(2026, 12, 12, 12),
          modelPicker: ChatModelPickerPrompt(
            providers: [
              ChatModelPickerProvider(
                slug: 'local',
                name: 'Local server',
                totalModels: 0,
              ),
            ],
          ),
        );
        await tester.pumpWidget(
          modelPanel(prompt, isSubmitting: false, responses: responses),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('model-provider-local')),
        );
        await tester.pump();
        await tester.enterText(
          find.byKey(const ValueKey<String>('model-picker-custom-input')),
          'qwen3-coder',
        );
        await tester.pumpWidget(
          modelPanel(prompt, isSubmitting: true, responses: responses),
        );

        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.tap(
          find.byKey(const ValueKey<String>('model-picker-custom-submit')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('model-picker-cancel-button')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('model-picker-back-button')),
        );
        await tester.pump();

        expect(responses, isEmpty);
        expect(find.text('Providers'), findsOneWidget);
        expect(find.text('qwen3-coder'), findsOneWidget);
      },
      variant: TargetPlatformVariant.all(),
    );

    testWidgets('should ignore taps on providers while a model is being sent', (
      tester,
    ) async {
      await tester.pumpWidget(
        modelPanel(modelPrompt, isSubmitting: true, responses: []),
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('model-provider-anthropic')),
      );
      await tester.pump();

      expect(find.text('Providers'), findsNothing);
      expect(find.text('OpenRouter'), findsOneWidget);
    });

    testWidgets(
      'should ignore taps on listed models while a model is being sent',
      (tester) async {
        final responses = <ChatPromptResponse>[];
        await tester.pumpWidget(
          modelPanel(modelPrompt, isSubmitting: false, responses: responses),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('model-provider-anthropic')),
        );
        await tester.pumpWidget(
          modelPanel(modelPrompt, isSubmitting: true, responses: responses),
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('model-option-claude-opus-4.5')),
        );
        await tester.pump();

        expect(responses, isEmpty);
      },
    );

    testWidgets(
      'should ignore taps on found models while a model is being sent',
      (tester) async {
        final responses = <ChatPromptResponse>[];
        await tester.pumpWidget(
          modelPanel(modelPrompt, isSubmitting: false, responses: responses),
        );
        await tester.enterText(find.byType(TextField), 'opus');
        await tester.pumpWidget(
          modelPanel(modelPrompt, isSubmitting: true, responses: responses),
        );

        await tester.tap(
          find.byKey(
            const ValueKey<String>(
              'model-search-match-anthropic-claude-opus-4.5',
            ),
          ),
        );
        await tester.pump();

        expect(responses, isEmpty);
      },
    );

    testWidgets('should submit cancel when Cancel is tapped', (tester) async {
      final responses = <ChatPromptResponse>[];
      await tester.pumpWidget(
        _wrapScreen(
          Align(
            alignment: Alignment.bottomCenter,
            child: PromptPanel(
              prompt: modelPrompt,
              onRespond: (response) async {
                responses.add(response);
                return true;
              },
            ),
          ),
        ),
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('model-picker-cancel-button')),
      );
      await tester.pump();

      expect(responses, const [ChatCancelPromptResponse()]);
    });
  });

  group('ChoicePickerPanel', () {
    test('should preserve localized titles containing a Latin model name', () {
      final header = parseChoicePickerHeader(
        ChatChoicePickerPrompt(title: '**切换模型 GPT**', choices: const []),
      );

      expect(header.title, '切换模型 GPT');
      expect(header.headerLabel, '切换模型');
    });

    test(
      'should parse Hermes reasoning markdown subtitle into structured facts',
      () {
        final parsed = parseChoicePickerHeader(
          ChatChoicePickerPrompt(
            title: '🧠 **Reasoning Settings**',
            subtitle:
                '**Effort:** `medium (default)`\n'
                '**Scope:** global config\n'
                '**Display:** off\n\n'
                'Pick an option:',
            choices: const [],
          ),
        );

        expect(parsed.headerLabel, 'Reasoning');
        expect(parsed.title, 'Reasoning Settings');
        expect(parsed.facts, const [
          ChoicePickerFact(label: 'Effort', value: 'medium (default)'),
          ChoicePickerFact(label: 'Scope', value: 'global config'),
          ChoicePickerFact(label: 'Display', value: 'off'),
        ]);
        expect(parsed.fallbackSubtitle, isNull);
      },
    );

    testWidgets(
      'should render /reasoning choices, mark current, and submit selection',
      (tester) async {
        final responses = <ChatPromptResponse>[];
        final prompt = ChatActivePrompt(
          promptId: 'choice_picker:cp-reasoning',
          conversationId: 'conv-1',
          kind: ChatPromptKind.choicePicker,
          timestamp: DateTime.utc(2026, 12, 12, 12),
          choicePicker: ChatChoicePickerPrompt(
            title: '🧠 **Reasoning Settings**',
            subtitle:
                '**Effort:** `medium`\n**Scope:** global\n\nPick an option:',
            choices: const [
              ChatChoicePickerOption(value: 'low', label: 'low'),
              ChatChoicePickerOption(
                value: 'medium',
                label: 'medium',
                isCurrent: true,
              ),
              ChatChoicePickerOption(value: 'high', label: 'high'),
            ],
          ),
        );

        await tester.pumpWidget(
          _wrapScreen(
            Align(
              alignment: Alignment.bottomCenter,
              child: PromptPanel(
                prompt: prompt,
                onRespond: (response) async {
                  responses.add(response);
                  return true;
                },
              ),
            ),
          ),
        );

        expect(find.text('Reasoning'), findsOneWidget);
        expect(find.text('Reasoning Settings'), findsOneWidget);
        expect(find.text('Current'), findsOneWidget);
        expect(find.text('Cancel'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey<String>('choice-option-high')),
        );
        await tester.pump();

        expect(responses, const [ChatChoiceSelectionResponse('high')]);
      },
    );

    testWidgets('should ignore taps while a choice is being sent', (
      tester,
    ) async {
      final responses = <ChatPromptResponse>[];
      await tester.pumpWidget(
        _wrapScreen(
          PromptPanel(
            prompt: ChatActivePrompt(
              promptId: 'choice_picker:cp-reasoning',
              conversationId: 'conv-1',
              kind: ChatPromptKind.choicePicker,
              timestamp: DateTime.utc(2026, 12, 12, 12),
              choicePicker: ChatChoicePickerPrompt(
                title: 'Reasoning Settings',
                choices: const [
                  ChatChoicePickerOption(value: 'high', label: 'high'),
                ],
              ),
            ),
            isSubmitting: true,
            onRespond: (response) async {
              responses.add(response);
              return true;
            },
          ),
        ),
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('choice-option-high')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('choice-picker-cancel-button')),
      );
      await tester.pump();

      expect(responses, isEmpty);
    });

    testWidgets('should render usage-limit offer with Hermes offers header and '
        'Not now button', (tester) async {
      final responses = <ChatPromptResponse>[];
      final offer = ChatActivePrompt(
        promptId: 'choice_picker:cp-offer',
        conversationId: 'conv-1',
        kind: ChatPromptKind.choicePicker,
        timestamp: DateTime.utc(2026, 12, 12, 12),
        choicePicker: ChatChoicePickerPrompt(
          title: 'Keep going on another model:',
          isOffer: true,
          choices: const [
            ChatChoicePickerOption(
              value: 'claude-haiku-4.5',
              label: 'Switch to claude-haiku-4.5 (cheaper)',
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        _wrapScreen(
          Align(
            alignment: Alignment.bottomCenter,
            child: PromptPanel(
              prompt: offer,
              onRespond: (response) async {
                responses.add(response);
                return true;
              },
            ),
          ),
        ),
      );

      expect(find.text('Hermes offers'), findsOneWidget);
      expect(find.text('Not now'), findsOneWidget);
      expect(find.text('Keep going on another model:'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('choice-picker-cancel-button')),
      );
      await tester.pump();

      expect(responses, const [ChatCancelPromptResponse()]);
    });
  });

  group('SlashConfirmPanel', () {
    testWidgets('should ignore taps while a decision is being sent', (
      tester,
    ) async {
      final responses = <ChatPromptResponse>[];
      await tester.pumpWidget(
        _wrapScreen(
          PromptPanel(
            prompt: ChatActivePrompt(
              promptId: 'slash_confirm:sc-1',
              conversationId: 'conv-1',
              kind: ChatPromptKind.slashConfirm,
              timestamp: DateTime.utc(2026, 12, 12, 12),
              slashConfirm: ChatSlashConfirmPrompt(
                title: '/undo',
                message: 'This removes the last exchange from history.',
                actions: const [
                  ChatSlashConfirmAction(
                    label: 'Approve Once',
                    choice: 'once',
                    style: ChatPromptActionStyle.primary,
                  ),
                  ChatSlashConfirmAction(
                    label: 'Cancel',
                    choice: 'cancel',
                    style: ChatPromptActionStyle.secondary,
                  ),
                ],
              ),
            ),
            isSubmitting: true,
            onRespond: (response) async {
              responses.add(response);
              return true;
            },
          ),
        ),
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('slash-confirm-action-once')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('slash-confirm-action-cancel')),
      );
      await tester.pump();

      expect(responses, isEmpty);
    });

    testWidgets('should show confirm header, strip duplicate heading, and '
        'submit decisions', (tester) async {
      final responses = <ChatPromptResponse>[];
      final prompt = ChatActivePrompt(
        promptId: 'slash_confirm:sc-1',
        conversationId: 'conv-1',
        kind: ChatPromptKind.slashConfirm,
        timestamp: DateTime.utc(2026, 12, 12, 12),
        slashConfirm: ChatSlashConfirmPrompt(
          title: '/undo',
          message:
              '⚠️ **Confirm /undo**\n\n'
              'This removes the last user/assistant exchange from history.',
          actions: const [
            ChatSlashConfirmAction(
              label: 'Approve Once',
              choice: 'once',
              style: ChatPromptActionStyle.primary,
            ),
            ChatSlashConfirmAction(
              label: 'Always Approve',
              choice: 'always',
              style: ChatPromptActionStyle.secondary,
            ),
            ChatSlashConfirmAction(
              label: 'Cancel',
              choice: 'cancel',
              style: ChatPromptActionStyle.secondary,
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        _wrapScreen(
          Align(
            alignment: Alignment.bottomCenter,
            child: PromptPanel(
              prompt: prompt,
              onRespond: (response) async {
                responses.add(response);
                return true;
              },
            ),
          ),
        ),
      );

      expect(find.text('Confirm /undo'), findsOneWidget);
      expect(find.text('command'), findsOneWidget);
      expect(find.text('Approve Once'), findsOneWidget);
      expect(find.text('Always Approve'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('slash-confirm-action-always')),
      );
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('slash-confirm-action-cancel')),
      );
      await tester.pump();

      expect(responses, const [
        ChatSlashConfirmDecisionResponse('always'),
        ChatCancelPromptResponse(),
      ]);
    });
  });

  group('ConversationScreen menu integration', () {
    testWidgets('should replace composer with menu panel without showing '
        'waiting activity line', (tester) async {
      final now = DateTime.utc(2026, 12, 12, 12);
      final menuPrompt = ChatActivePrompt(
        promptId: 'choice_picker:cp-1',
        conversationId: 'conv-1',
        kind: ChatPromptKind.choicePicker,
        timestamp: now,
        choicePicker: ChatChoicePickerPrompt(
          title: 'Keep going on another model:',
          isOffer: true,
          choices: const [
            ChatChoicePickerOption(
              value: 'claude-haiku-4.5',
              label: 'Switch to claude-haiku-4.5 (cheaper)',
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.dark(),
          builder: withDraftScope,
          home: ConversationScreen(
            conversation: Conversation(
              id: 'conv-1',
              title: 'Deliveries',
              createdAt: now,
              updatedAt: now,
            ),
            timeline: [
              PersistedMessageEntry(
                ChatMessage(
                  localId: 1,
                  serverMessageId: 1,
                  conversationId: 'conv-1',
                  role: ChatMessageRole.user,
                  content: '/reasoning',
                  createdAt: now,
                ),
              ),
            ],
            isWorking: false,
            failedTurn: FailedTurnState(
              conversationId: 'conv-1',
              failedAt: now,
              error: 'Usage limit reached',
            ),
            activePrompt: menuPrompt,
            onOpenMenu: () {},
            onStartNewConversation: () {},
            onSubmitMessage: (_, {required attachments}) async => true,
            onRespondToPrompt: (_, _) async => true,
          ),
        ),
      );

      expect(
        find.byKey(const ValueKey<String>('prompt-panel')),
        findsOneWidget,
      );
      expect(find.text('Hermes offers'), findsOneWidget);
      expect(find.text('Stopped · usage limit'), findsOneWidget);
      expect(find.text('Waiting for your answer'), findsNothing);
      expect(find.text('Try again'), findsNothing);
      expect(find.byType(ChatComposer), findsNothing);
    });
  });
}
