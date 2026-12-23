import 'dart:convert';

import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _removedChatsKey = 'apollo.assistant.removed_chats';

final class SharedPreferencesRemovedChats implements RemovedChatsRepository {
  const new(this._preferences);

  final SharedPreferencesAsync _preferences;

  @override
  Future<Map<String, int?>> load() async {
    final saved = await _preferences.getString(_removedChatsKey);
    if (saved == null) return {};
    return Map<String, int?>.from(jsonDecode(saved) as Map<String, Object?>);
  }

  @override
  Future<void> save(Map<String, int?> latestMessageIds) =>
      _preferences.setString(_removedChatsKey, jsonEncode(latestMessageIds));
}
