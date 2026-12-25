abstract interface class ChatShelfRepository() {
  /// Null until something is saved, and again once it is cleared.
  Future<List<String>?> load();

  Future<void> save(List<String> ids);

  Future<void> clear();
}

/// The chats beside the assistant's bubble, by id, in the order they were
/// opened. Each stays until the user takes it out or deletes it, or until the
/// assistant starts over.
final class ChatShelf._(
  final ChatShelfRepository _repository,
  List<String>? ids,
) {
  static Future<ChatShelf> load(ChatShelfRepository repository) async =>
      ChatShelf._(repository, await repository.load());

  final List<String> _ids = [...?ids];
  bool _wasUsed = ids != null;

  Iterable<String> get ids => _ids;

  /// Whether it ever held a chat, so that an empty one was emptied since.
  bool get wasUsed => _wasUsed;

  bool contains(String id) => _ids.contains(id);

  void add(String id) {
    if (_ids.contains(id)) return;
    _ids.add(id);
    _wasUsed = true;
    _save();
  }

  void remove(String id) {
    if (_ids.remove(id)) _save();
  }

  void empty() {
    if (_ids.isEmpty) return;
    _ids.clear();
    _save();
  }

  void clear() {
    _ids.clear();
    _wasUsed = false;
    _repository.clear().ignore();
  }

  void _save() => _repository.save([..._ids]).ignore();
}
