/// Something new in a chat. `messageId` is null when it isn't a message.
typedef ChatNews = ({DateTime at, int? messageId});

/// `news` are the chats with something new. It is `complete` when Apollo is in
/// front and up to date with Hermes, so a chat that isn't listed has no news.
/// `lastChat` is null when the bubble should bring back a chat Hermes hasn't
/// seen yet.
typedef AssistantBubbleReport = ({
  Map<String, ChatNews> news,
  String? lastChat,
  bool complete,
});

/// What the assistant's bubble shows and opens while Apollo isn't running.
abstract interface class AssistantBubbleRepository {
  Future<bool> isAlwaysShown();

  Future<void> setAlwaysShown({required bool shown});

  Future<void> report(AssistantBubbleReport report);

  Future<void> addNews(String conversationId, ChatNews news);

  Future<void> markRead(String conversationId, int throughId);

  /// Forgets everything about the chats, but not the setting.
  Future<void> forgetChats();
}
