abstract interface class ChatShelfRepository() {
  /// When the user last looked at each chat, in the order of the row. Null
  /// until something is saved, and again once it is cleared.
  Future<Map<String, DateTime>?> load();

  Future<void> save(Map<String, DateTime> chats);

  Future<void> clear();
}

/// The chats beside the assistant's bubble, by id, in the order they were
/// opened. Each stays until the user takes it out, deletes it or drops the
/// assistant on the X, or until it was idle for as long as the user chose.
final class ChatShelf._(
  final ChatShelfRepository _repository,
  final DateTime Function() _now,
  Map<String, DateTime>? chats,
) {
  static Future<ChatShelf> load(
    ChatShelfRepository repository, {
    required DateTime Function() now,
  }) async => ChatShelf._(repository, now, await repository.load());

  final Map<String, DateTime> _lastLooks = {...?chats};
  bool _wasUsed = chats != null;

  Iterable<String> get ids => _lastLooks.keys;

  /// Whether it ever held a chat, so that an empty one was emptied since.
  bool get wasUsed => _wasUsed;

  bool contains(String id) => _lastLooks.containsKey(id);

  /// Also counts as a look at a chat that is there already.
  void add(String id) {
    _lastLooks[id] = _now();
    _wasUsed = true;
    _save();
  }

  void noteLook(String id) {
    if (contains(id)) add(id);
  }

  /// How long a chat can still stay if it may be idle for [limit]. That time
  /// has run out at zero and below.
  Duration timeLeft(
    String id, {
    required Duration limit,
    required DateTime? lastMessageAt,
  }) {
    final lastLook = _lastLooks[id]!;
    final lastActivity =
        lastMessageAt != null && lastMessageAt.isAfter(lastLook)
        ? lastMessageAt
        : lastLook;
    return lastActivity.add(limit).difference(_now());
  }

  void remove(String id) {
    if (_lastLooks.remove(id) != null) _save();
  }

  void empty() {
    if (_lastLooks.isEmpty) return;
    _lastLooks.clear();
    _save();
  }

  void clear() {
    _lastLooks.clear();
    _wasUsed = false;
    _repository.clear().ignore();
  }

  void _save() => _repository.save({..._lastLooks}).ignore();
}
