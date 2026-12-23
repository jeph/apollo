import 'package:apollo/chat/domain/chat_models.dart';

/// Remembers which message was the latest when a chat left the row, by chat id.
abstract interface class RemovedChatsRepository {
  Future<Map<String, int?>> load();

  Future<void> save(Map<String, int?> latestMessageIds);
}

final class ChatShelf {
  new _(this._repository, this._removed);

  static Future<ChatShelf> load(RemovedChatsRepository repository) async =>
      ChatShelf._(repository, await repository.load());

  final RemovedChatsRepository _repository;
  final Map<String, int?> _removed;

  /// Puts the most recent chats first again, for a sheet that just opened.
  void reset() {}

  /// The chats of the row, best first. Show as many as fit.
  List<Conversation> arrange(
    List<Conversation> recent, {
    required String? openId,
    required int capacity,
  }) => recent;

  /// Takes the chat out until it gets a new message or is opened.
  void remove(Conversation chat) {
    _removed[chat.id] = chat.latestMessageId;
    _repository.save(_removed).ignore();
  }
}
