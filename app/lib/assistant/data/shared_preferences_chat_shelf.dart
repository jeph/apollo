import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/shared/utc_epoch.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _chatsKey = 'apollo.assistant.row';

final class const SharedPreferencesChatShelf(
  final SharedPreferencesAsync _preferences,
) implements ChatShelfRepository {
  @override
  Future<Map<String, DateTime>?> load() async {
    final stored = await _preferences.getStringList(_chatsKey);
    if (stored == null) return null;
    return Map.fromEntries(stored.map(_decode));
  }

  @override
  Future<void> save(Map<String, DateTime> chats) =>
      _preferences.setStringList(_chatsKey, [
        for (final MapEntry(key: id, value: lastLook) in chats.entries)
          '${toUtcEpochMs(lastLook)}:$id',
      ]);

  @override
  Future<void> clear() => _preferences.remove(_chatsKey);
}

MapEntry<String, DateTime> _decode(String chat) {
  final end = chat.indexOf(':');
  return MapEntry(
    chat.substring(end + 1),
    fromUtcEpochMs(int.parse(chat.substring(0, end))),
  );
}
