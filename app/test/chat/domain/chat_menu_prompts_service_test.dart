import 'dart:typed_data';

import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/chat_fakes.dart';

ChatGatewayTarget _testGatewayTarget() {
  return ChatGatewayTarget(
    relayUri: Uri.parse('ws://127.0.0.1:8080'),
    mailboxId: 'mbx-menu',
    deviceId: 'dev-menu',
    deviceSecret: Uint8List.fromList(List<int>.filled(32, 0x11)),
    pluginPublicKey: Uint8List.fromList(List<int>.filled(32, 0x22)),
  );
}

void main() {
  group('ChatService slash commands and menu prompts', () {
    test(
      'should fetch commands on connect and clear them on clearAllLocalData',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        stack.gatewayClient.availableCommands = [
          SlashCommand(
            name: 'model',
            description: 'Switch model',
            argsHint: '[model]',
          ),
          SlashCommand(
            name: 'reload',
            description: 'Reload MCP or skills',
            subcommands: const ['mcp', 'skills'],
          ),
        ];

        await stack.service.connect(_testGatewayTarget());
        await Future<void>.delayed(Duration.zero);

        expect(stack.gatewayClient.fetchCommandsCount, 1);
        expect(stack.service.commands.map((c) => c.name).toList(), [
          'model',
          'reload',
        ]);

        await stack.service.clearAllLocalData();

        expect(stack.service.commands, isEmpty);
      },
    );

    test(
      'should tolerate command fetch errors without failing connect',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        stack.gatewayClient.commandsError =
            const ChatGatewayUnavailableException('unsupported');

        await stack.service.connect(_testGatewayTarget());
        await Future<void>.delayed(Duration.zero);

        expect(stack.service.connectionSnapshot.isConnected, isTrue);
        expect(stack.service.commands, isEmpty);
      },
    );

    test('should keep menu prompts active after turn finishes without marking '
        'conversation working', () async {
      final stack = await TestChatStack.open();
      addTearDown(stack.dispose);
      await stack.service.connect(_testGatewayTarget());

      final now = DateTime.utc(2026, 12, 12, 12);
      final modelPrompt = ChatActivePrompt(
        promptId: 'model_picker:mp-1',
        conversationId: 'conv-1',
        kind: ChatPromptKind.modelPicker,
        timestamp: now,
        modelPicker: ChatModelPickerPrompt(
          currentModel: 'claude-sonnet-4.5',
          currentProvider: 'anthropic',
          currentProviderName: 'Anthropic',
          providers: [
            ChatModelPickerProvider(
              slug: 'anthropic',
              name: 'Anthropic',
              isCurrent: true,
              totalModels: 1,
              models: const [
                ChatModelPickerModel(
                  modelId: 'claude-opus-4.5',
                  label: 'claude-opus-4.5',
                ),
              ],
            ),
          ],
        ),
      );

      stack.gatewayClient
        ..emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.started,
            timestamp: now,
          ),
        )
        ..emitEvent(ChatPromptEvent(modelPrompt))
        ..emitEvent(
          ChatTurnEvent(
            conversationId: 'conv-1',
            status: ChatTurnStatus.finished,
            timestamp: now.add(const Duration(seconds: 1)),
          ),
        );
      await Future<void>.delayed(Duration.zero);

      expect(stack.service.activeTurnConversations, isEmpty);
      expect(stack.service.openPromptsFor('conv-1'), [modelPrompt]);
    });

    test(
      'should dispatch model selection with provider and keep guard follow-up '
      'confirm active',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        final now = DateTime.utc(2026, 12, 12, 12);
        final guardPrompt = ChatActivePrompt(
          promptId: 'slash_confirm:guard-1',
          conversationId: 'conv-1',
          kind: ChatPromptKind.slashConfirm,
          timestamp: now.add(const Duration(seconds: 2)),
          slashConfirm: ChatSlashConfirmPrompt(
            title: 'Expensive Model Warning',
            message: 'This model costs 5x more.',
            actions: const [
              ChatSlashConfirmAction(
                label: 'Switch anyway',
                choice: 'once',
                style: ChatPromptActionStyle.danger,
              ),
              ChatSlashConfirmAction(
                label: 'Cancel',
                choice: 'cancel',
                style: ChatPromptActionStyle.secondary,
              ),
            ],
          ),
        );
        stack.gatewayClient.onRespondToPrompt = (recorded) async {
          if (recorded.promptId == 'model_picker:mp-2') {
            stack.gatewayClient.emitEvent(ChatPromptEvent(guardPrompt));
          }
          return ChatRespondReceipt(
            promptId: recorded.promptId,
            conversationId: recorded.conversationId,
            accepted: true,
            reason: ChatPromptCloseReason.answered,
          );
        };
        await stack.service.connect(_testGatewayTarget());

        final modelPrompt = ChatActivePrompt(
          promptId: 'model_picker:mp-2',
          conversationId: 'conv-1',
          kind: ChatPromptKind.modelPicker,
          timestamp: now,
          modelPicker: ChatModelPickerPrompt(
            providers: [
              ChatModelPickerProvider(
                slug: 'anthropic',
                name: 'Anthropic',
                totalModels: 1,
                models: const [
                  ChatModelPickerModel(
                    modelId: 'claude-opus-4.5',
                    label: 'claude-opus-4.5',
                  ),
                ],
              ),
            ],
          ),
        );
        stack.gatewayClient.emitEvent(ChatPromptEvent(modelPrompt));
        await Future<void>.delayed(Duration.zero);

        await stack.service.respondToPrompt(
          promptId: modelPrompt.promptId,
          response: const ChatModelSelectionResponse(
            provider: 'anthropic',
            modelId: 'claude-opus-4.5',
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(
          stack.gatewayClient.promptResponses.single,
          RecordedPromptResponse(
            promptId: 'model_picker:mp-2',
            conversationId: 'conv-1',
            provider: 'anthropic',
            choice: 'claude-opus-4.5',
          ),
        );
        expect(stack.service.openPromptsFor('conv-1'), [guardPrompt]);
        expect(stack.service.liveActivitySteps['conv-1'], isNull);

        await stack.service.respondToPrompt(
          promptId: guardPrompt.promptId,
          response: const ChatSlashConfirmDecisionResponse('once'),
        );

        expect(
          stack.gatewayClient.promptResponses.last,
          RecordedPromptResponse(
            promptId: 'slash_confirm:guard-1',
            conversationId: 'conv-1',
            choice: 'once',
          ),
        );
        expect(stack.service.openPrompts, isEmpty);
      },
    );

    test(
      'should send cancel flag when dismissing choice picker or slash confirm',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        await stack.service.connect(_testGatewayTarget());

        final offerPrompt = ChatActivePrompt(
          promptId: 'choice_picker:cp-1',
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
        stack.gatewayClient
          ..emitEvent(
            ChatTurnEvent(
              conversationId: 'conv-1',
              status: ChatTurnStatus.failed,
              timestamp: DateTime.utc(2026, 12, 12, 12),
              error: 'Usage limit reached',
            ),
          )
          ..emitEvent(ChatPromptEvent(offerPrompt));
        await Future<void>.delayed(Duration.zero);

        expect(stack.service.openPromptsFor('conv-1'), [offerPrompt]);
        expect(
          stack.service.failedTurns['conv-1']?.error,
          'Usage limit reached',
        );

        await stack.service.respondToPrompt(
          promptId: offerPrompt.promptId,
          response: const ChatCancelPromptResponse(),
        );

        expect(
          stack.gatewayClient.promptResponses.single,
          RecordedPromptResponse(
            promptId: 'choice_picker:cp-1',
            conversationId: 'conv-1',
            cancel: true,
          ),
        );
        expect(stack.service.openPrompts, isEmpty);
      },
    );
  });
}
