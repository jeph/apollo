import 'package:characters/characters.dart';

const defaultAgentName = 'Apollo';

/// In Unicode code points, as the plugin counts them.
const maxAgentNameLength = 32;

final _blanks = RegExp(r'\s+');

/// Null when [raw] leaves the agent with its default name.
String? customAgentName(String raw) {
  var name = '';
  for (final character in raw.trim().replaceAll(_blanks, ' ').characters) {
    final longer = '$name$character';
    if (longer.runes.length > maxAgentNameLength) break;
    name = longer;
  }
  name = name.trimRight();
  return name.isEmpty || name == defaultAgentName ? null : name;
}
