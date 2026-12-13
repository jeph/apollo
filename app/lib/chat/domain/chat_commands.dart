import 'package:apollo/shared/collections/list_equality.dart';
import 'package:meta/meta.dart';

enum FollowUp {
  queue,
  steer;

  String get command => '/$name';

  static FollowUp? fromText(String text) {
    final input = text.trimLeft();
    if (!input.startsWith('/')) return null;
    for (final action in values) {
      if (input == action.command || input.startsWith('${action.command} ')) {
        return action;
      }
    }
    return null;
  }

  String payload(String text) =>
      text.trimLeft().substring(command.length).trimLeft();

  String apply(String body) => body.isEmpty ? command : '$command $body';
}

@immutable
final class SlashCommand {
  new({
    required this.name,
    required this.description,
    List<String> aliases = const [],
    this.argsHint,
    this.category,
    List<String> subcommands = const [],
  }) : aliases = List<String>.unmodifiable(aliases),
       subcommands = List<String>.unmodifiable(subcommands);

  final String name;
  final String description;
  final List<String> aliases;
  final String? argsHint;
  final String? category;
  final List<String> subcommands;

  bool get expectsArguments =>
      (argsHint != null && argsHint!.trim().isNotEmpty) ||
      subcommands.isNotEmpty;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is SlashCommand &&
            other.name == name &&
            other.description == description &&
            other.argsHint == argsHint &&
            other.category == category &&
            listsEqual(other.aliases, aliases) &&
            listsEqual(other.subcommands, subcommands));
  }

  @override
  int get hashCode => Object.hash(
    name,
    description,
    Object.hashAll(aliases),
    argsHint,
    category,
    Object.hashAll(subcommands),
  );

  @override
  String toString() =>
      'SlashCommand(name: $name, aliases: ${aliases.length}, '
      'subcommands: ${subcommands.length})';
}

@immutable
final class SlashCommandSuggestion {
  const new({
    required this.command,
    required this.displayCommand,
    required this.insertText,
    required this.description,
    this.subcommand,
  });

  final SlashCommand command;
  final String displayCommand;
  final String insertText;
  final String description;
  final String? subcommand;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is SlashCommandSuggestion &&
            other.command == command &&
            other.displayCommand == displayCommand &&
            other.insertText == insertText &&
            other.description == description &&
            other.subcommand == subcommand);
  }

  @override
  int get hashCode =>
      Object.hash(command, displayCommand, insertText, description, subcommand);
}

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
  if (query.isEmpty) {
    return commands.map(_suggestionForCommand).toList(growable: false);
  }

  final namePrefixMatches = <SlashCommandSuggestion>[];
  final aliasPrefixMatches = <SlashCommandSuggestion>[];
  final substringMatches = <SlashCommandSuggestion>[];

  for (final command in commands) {
    final lowerName = command.name.toLowerCase();
    if (lowerName.startsWith(query)) {
      namePrefixMatches.add(_suggestionForCommand(command));
      continue;
    }
    var aliasPrefix = false;
    var substring = lowerName.contains(query);
    for (final alias in command.aliases) {
      final lowerAlias = alias.toLowerCase();
      if (lowerAlias.startsWith(query)) {
        aliasPrefix = true;
        break;
      }
      substring = substring || lowerAlias.contains(query);
    }
    if (aliasPrefix) {
      aliasPrefixMatches.add(_suggestionForCommand(command));
    } else if (substring) {
      substringMatches.add(_suggestionForCommand(command));
    }
  }

  return <SlashCommandSuggestion>[
    ...namePrefixMatches,
    ...aliasPrefixMatches,
    ...substringMatches,
  ];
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
    final suggestion = SlashCommandSuggestion(
      command: parent,
      displayCommand: display,
      insertText: display,
      description: parent.description,
      subcommand: subcommand,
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
  return SlashCommandSuggestion(
    command: command,
    displayCommand: display,
    insertText: command.expectsArguments ? '$display ' : display,
    description: command.description,
  );
}
