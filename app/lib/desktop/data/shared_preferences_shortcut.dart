import 'package:apollo/desktop/domain/global_shortcut.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _shortcutKey = 'apollo.assistant.shortcut';

final class const SharedPreferencesShortcut(
  final SharedPreferencesAsync _preferences,
) implements ShortcutRepository {
  @override
  Future<KeyCombination?> load() async {
    final parts = await _preferences.getStringList(_shortcutKey);
    final key = parts == null || parts.isEmpty
        ? null
        : int.tryParse(parts.last);
    if (key == null) return null;
    return KeyCombination(
      key: key,
      control: parts!.contains('control'),
      alt: parts.contains('alt'),
      shift: parts.contains('shift'),
      meta: parts.contains('meta'),
    );
  }

  @override
  Future<void> save(KeyCombination keys) =>
      _preferences.setStringList(_shortcutKey, [
        if (keys.control) 'control',
        if (keys.alt) 'alt',
        if (keys.shift) 'shift',
        if (keys.meta) 'meta',
        '${keys.key}',
      ]);
}
