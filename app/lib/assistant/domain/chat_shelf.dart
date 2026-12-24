abstract interface class ChatShelfRepository {
  Future<List<String>> load();

  Future<void> save(List<String> ids);
}

/// The chats beside the assistant's bubble, by id, in the order they were
/// opened. Each stays until the user takes it out or deletes it.
final class ChatShelf {
  new _(this._repository, this._ids);

  static Future<ChatShelf> load(ChatShelfRepository repository) async =>
      ChatShelf._(repository, [...await repository.load()]);

  final ChatShelfRepository _repository;
  final List<String> _ids;

  Iterable<String> get ids => _ids;

  void add(String id) {
    if (_ids.contains(id)) return;
    _ids.add(id);
    _save();
  }

  void remove(String id) {
    if (_ids.remove(id)) _save();
  }

  void clear() {
    _ids.clear();
    _save();
  }

  void _save() => _repository.save([..._ids]).ignore();
}
