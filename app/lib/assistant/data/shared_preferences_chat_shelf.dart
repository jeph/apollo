import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _openChatsKey = 'apollo.assistant.open_chats';

final class SharedPreferencesChatShelf implements ChatShelfRepository {
  const new(this._preferences);

  final SharedPreferencesAsync _preferences;

  @override
  Future<List<String>?> load() => _preferences.getStringList(_openChatsKey);

  @override
  Future<void> save(List<String> ids) =>
      _preferences.setStringList(_openChatsKey, ids);

  @override
  Future<void> clear() => _preferences.remove(_openChatsKey);
}
