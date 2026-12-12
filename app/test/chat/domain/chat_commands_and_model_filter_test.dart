import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/model_picker_filter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final sampleCommands = <SlashCommand>[
    SlashCommand(
      name: 'model',
      description: 'Switch model (session-scoped; --global to persist)',
      argsHint: '[provider:]model',
      category: 'Configuration',
    ),
    SlashCommand(
      name: 'moa',
      description: 'Run one prompt through Mixture of Agents',
      argsHint: '<prompt>',
      category: 'Tools',
    ),
    SlashCommand(
      name: 'new',
      description: 'Start a fresh session',
      aliases: const ['reset'],
      category: 'Session',
    ),
    SlashCommand(
      name: 'reload',
      description: 'Reload MCP servers or skills',
      subcommands: const ['mcp', 'skills'],
      category: 'Configuration',
    ),
    SlashCommand(
      name: 'status',
      description: 'Show session status',
      category: 'Session',
    ),
  ];

  group('filterSlashCommandSuggestions', () {
    test('should return empty list for non-slash or multiline text', () {
      expect(filterSlashCommandSuggestions(sampleCommands, ''), isEmpty);
      expect(filterSlashCommandSuggestions(sampleCommands, 'hello'), isEmpty);
      expect(
        filterSlashCommandSuggestions(sampleCommands, '/model\nnext line'),
        isEmpty,
      );
    });

    test(
      'should list all commands in registry order when typing bare slash',
      () {
        final results = filterSlashCommandSuggestions(sampleCommands, '/');

        expect(results.map((item) => item.displayCommand).toList(), [
          '/model',
          '/moa',
          '/new',
          '/reload',
          '/status',
        ]);
        expect(results.first.insertText, '/model ');
        expect(results[2].insertText, '/new');
      },
    );

    test('should rank prefix matches ahead of alias and substring matches', () {
      final results = filterSlashCommandSuggestions(sampleCommands, '/re');

      expect(results.map((item) => item.displayCommand).toList(), [
        '/reload',
        '/new',
      ]);
    });

    test('should suggest matching subcommands after command and space', () {
      final allSubcommands = filterSlashCommandSuggestions(
        sampleCommands,
        '/reload ',
      );
      expect(allSubcommands.map((item) => item.displayCommand).toList(), [
        '/reload mcp',
        '/reload skills',
      ]);
      expect(allSubcommands.first.insertText, '/reload mcp');

      final filtered = filterSlashCommandSuggestions(
        sampleCommands,
        '/reload m',
      );
      expect(filtered.map((item) => item.displayCommand).toList(), [
        '/reload mcp',
      ]);
    });

    test('should dismiss suggestions once extra arguments are typed', () {
      expect(
        filterSlashCommandSuggestions(sampleCommands, '/model claude'),
        isEmpty,
      );
      expect(
        filterSlashCommandSuggestions(sampleCommands, '/reload mcp extra'),
        isEmpty,
      );
    });
  });

  group('isSlashCommandText', () {
    test(
      'should recognize single-line slash commands and reject plain text',
      () {
        expect(isSlashCommandText('/model'), isTrue);
        expect(isSlashCommandText('  /reload mcp  '), isTrue);
        expect(isSlashCommandText('/'), isFalse);
        expect(isSlashCommandText('hello /model'), isFalse);
        expect(isSlashCommandText('/model\nextra'), isFalse);
      },
    );
  });

  group('modelPickerFilter', () {
    final picker = ChatModelPickerPrompt(
      currentModel: 'claude-sonnet-4.5',
      currentProvider: 'anthropic',
      currentProviderName: 'Anthropic',
      providers: [
        ChatModelPickerProvider(
          slug: 'anthropic',
          name: 'Anthropic',
          isCurrent: true,
          totalModels: 3,
          models: const [
            ChatModelPickerModel(
              modelId: 'claude-opus-4.5',
              label: 'claude-opus-4.5',
            ),
            ChatModelPickerModel(
              modelId: 'claude-sonnet-4.5',
              label: 'claude-sonnet-4.5',
              isCurrent: true,
            ),
            ChatModelPickerModel(
              modelId: 'claude-opus-4.1',
              label: 'claude-opus-4.1',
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
            ChatModelPickerModel(
              modelId: 'anthropic/claude-opus-4.1',
              label: 'anthropic/claude-opus-4.1',
            ),
            ChatModelPickerModel(
              modelId: 'openai/gpt-5',
              label: 'openai/gpt-5',
            ),
          ],
        ),
      ],
    );

    test(
      'should search matching models across all providers case-insensitively',
      () {
        final result = searchModelPickerAcrossProviders(picker, 'OPUS');

        expect(result.matchedProviderCount, 2);
        expect(
          result.matches
              .map((match) => '${match.provider.slug}:${match.model.modelId}')
              .toList(),
          [
            'anthropic:claude-opus-4.5',
            'anthropic:claude-opus-4.1',
            'openrouter:anthropic/claude-opus-4.5',
            'openrouter:anthropic/claude-opus-4.1',
          ],
        );
        expect(
          formatCrossProviderSearchSummary(
            result.matches.length,
            result.matchedProviderCount,
          ),
          '4 models in 2 providers',
        );
      },
    );

    test('should match all models under a provider when query matches '
        'provider name', () {
      final result = searchModelPickerAcrossProviders(picker, 'openrouter');

      expect(result.matchedProviderCount, 1);
      expect(result.matches.length, 3);
    });

    test('should filter models within a single provider', () {
      final filtered = filterProviderModels(picker.providers.first, 'sonnet');

      expect(filtered.map((model) => model.modelId).toList(), [
        'claude-sonnet-4.5',
      ]);
    });
  });
}
