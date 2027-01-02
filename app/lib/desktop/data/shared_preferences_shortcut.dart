import 'package:apollo/desktop/domain/global_shortcut.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _shortcutKey = 'apollo.assistant.shortcut';

final class const SharedPreferencesShortcut(
  final SharedPreferencesAsync _preferences,
) implements ShortcutRepository {
  @override
  Future<KeyCombination?> load() async {
    final stored = await _preferences.getStringList(_shortcutKey);
    if (stored case [...final modifiers, final code, final name]) {
      if (int.tryParse(code) case final key?) {
        return KeyCombination(
          key: key,
          name: name,
          control: modifiers.contains('control'),
          alt: modifiers.contains('alt'),
          shift: modifiers.contains('shift'),
          meta: modifiers.contains('meta'),
        );
      }
    }
    return null;
  }

  @override
  Future<void> save(KeyCombination keys) =>
      _preferences.setStringList(_shortcutKey, [
        if (keys.control) 'control',
        if (keys.alt) 'alt',
        if (keys.shift) 'shift',
        if (keys.meta) 'meta',
        '${keys.key}',
        keys.name,
      ]);
}
