import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

@immutable
final class SlashCommand with ValueEquality {
  new({
    required this.name,
    required this.description,
    List<String> aliases = const [],
    this.argsHint,
    List<String> subcommands = const [],
  }) : aliases = List<String>.unmodifiable(aliases),
       subcommands = List<String>.unmodifiable(subcommands);

  final String name;
  final String description;
  final List<String> aliases;
  final String? argsHint;
  final List<String> subcommands;

  bool get expectsArguments =>
      (argsHint != null && argsHint!.trim().isNotEmpty) ||
      subcommands.isNotEmpty;

  @override
  List<Object?> get fields => [
    name,
    description,
    argsHint,
    aliases,
    subcommands,
  ];

  @override
  String toString() =>
      'SlashCommand(name: $name, aliases: ${aliases.length}, '
      'subcommands: ${subcommands.length})';
}

typedef SlashCommandSuggestion = ({
  String displayCommand,
  String insertText,
  String description,
});

bool isSlashCommandText(String raw) {
  final trimmed = raw.trim();
  return trimmed.startsWith('/') &&
      trimmed.length > 1 &&
      !trimmed.contains('\n') &&
      !trimmed.contains('\r');
}

List<SlashCommandSuggestion> filterSlashCommandSuggestions(
  List<SlashCommand> commands,
  String composerText,
) {
  if (commands.isEmpty ||
      !composerText.startsWith('/') ||
      composerText.contains('\n') ||
      composerText.contains('\r')) {
    return const [];
  }

  final body = composerText.substring(1);
  final firstSpaceIndex = body.indexOf(' ');
  if (firstSpaceIndex >= 0) {
    return _filterSubcommandSuggestions(
      commands,
      commandToken: body.substring(0, firstSpaceIndex).toLowerCase(),
      subcommandQuery: body.substring(firstSpaceIndex + 1).trimLeft(),
    );
  }

  final query = body.toLowerCase();
  final namePrefixMatches = <SlashCommandSuggestion>[];
  final aliasPrefixMatches = <SlashCommandSuggestion>[];
  final substringMatches = <SlashCommandSuggestion>[];

  for (final command in commands) {
    final name = command.name.toLowerCase();
    final aliases = [for (final alias in command.aliases) alias.toLowerCase()];
    final suggestion = _suggestionForCommand(command);
    if (name.startsWith(query)) {
      namePrefixMatches.add(suggestion);
    } else if (aliases.any((alias) => alias.startsWith(query))) {
      aliasPrefixMatches.add(suggestion);
    } else if ([name, ...aliases].any((text) => text.contains(query))) {
      substringMatches.add(suggestion);
    }
  }

  return [...namePrefixMatches, ...aliasPrefixMatches, ...substringMatches];
}

List<SlashCommandSuggestion> _filterSubcommandSuggestions(
  List<SlashCommand> commands, {
  required String commandToken,
  required String subcommandQuery,
}) {
  if (commandToken.isEmpty || subcommandQuery.contains(' ')) {
    return const [];
  }
  final parent = _findCommandByToken(commands, commandToken);
  if (parent == null || parent.subcommands.isEmpty) {
    return const [];
  }

  final query = subcommandQuery.toLowerCase();
  final prefixMatches = <SlashCommandSuggestion>[];
  final substringMatches = <SlashCommandSuggestion>[];

  for (final subcommand in parent.subcommands) {
    final lowerSub = subcommand.toLowerCase();
    final prefix = lowerSub.startsWith(query);
    if (!prefix && !lowerSub.contains(query)) continue;
    final display = '/${parent.name} $subcommand';
    final suggestion = (
      displayCommand: display,
      insertText: display,
      description: parent.description,
    );
    (prefix ? prefixMatches : substringMatches).add(suggestion);
  }

  return <SlashCommandSuggestion>[...prefixMatches, ...substringMatches];
}

SlashCommand? _findCommandByToken(List<SlashCommand> commands, String token) {
  for (final command in commands) {
    if (command.name.toLowerCase() == token ||
        command.aliases.any((alias) => alias.toLowerCase() == token)) {
      return command;
    }
  }
  return null;
}

SlashCommandSuggestion _suggestionForCommand(SlashCommand command) {
  final display = '/${command.name}';
  return (
    displayCommand: display,
    insertText: command.expectsArguments ? '$display ' : display,
    description: command.description,
  );
}
