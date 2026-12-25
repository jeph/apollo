import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/domain/last_assistant_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _viewKey = 'view';
const _newChat = 'new';
const _allChats = 'chats';
const _inbox = 'inbox';
const _chatPrefix = 'chat:';

/// Android reads this as well, in `BubbleMemory`.
final class SharedPreferencesAssistantView implements AssistantViewRepository {
  const new(this._preferences);

  final SharedPreferencesAsync _preferences;

  @override
  Future<AssistantView?> load() async =>
      switch (await _preferences.getString(_viewKey)) {
        _newChat => newChatView,
        _allChats => (place: AssistantPlace.allChats, conversationId: null),
        _inbox => (place: AssistantPlace.inbox, conversationId: null),
        final chat? when chat.startsWith(_chatPrefix) => (
          place: AssistantPlace.chat,
          conversationId: chat.substring(_chatPrefix.length),
        ),
        _ => null,
      };

  @override
  Future<void> save(AssistantView view) =>
      _preferences.setString(_viewKey, switch (view) {
        (place: AssistantPlace.allChats, conversationId: _) => _allChats,
        (place: AssistantPlace.inbox, conversationId: _) => _inbox,
        (place: AssistantPlace.chat, conversationId: null) => _newChat,
        (place: AssistantPlace.chat, conversationId: final id?) =>
          '$_chatPrefix$id',
      });
}
