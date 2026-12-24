import 'package:apollo/chat/domain/chat_models.dart';

abstract interface class RemovedChatsRepository {
  /// The id of the latest message each removed chat had, by chat id.
  Future<Map<String, int?>> load();

  Future<void> save(Map<String, int?> latestMessageIds);
}

/// The chats beside the assistant's bubble, and their order.
final class ChatShelf {
  new _(this._repository, this._removed);

  static Future<ChatShelf> load(RemovedChatsRepository repository) async =>
      ChatShelf._(repository, await repository.load());

  final RemovedChatsRepository _repository;
  final Map<String, int?> _removed;
  List<String> _order = const [];
  Set<String> _existing = const {};
  String? _openId;

  /// Puts the most recent chats first again, for a sheet that just opened.
  void reset() {
    _order = const [];
    _openId = null;
  }

  /// All chats of the shelf, of which the first [capacity] are in sight.
  /// [recent] has the most recent chat first.
  List<Conversation> arrange(
    List<Conversation> recent, {
    required String? openId,
    required int capacity,
  }) {
    final byId = {for (final chat in recent) chat.id: chat};
    _existing = byId.keys.toSet();
    _takeBack(byId, opened: openId == _openId ? null : openId);
    _openId = openId;

    final known = _order.toSet();
    final newest = <String>[];
    final older = <String>[];
    var seenKnown = false;
    for (final chat in recent) {
      if (known.contains(chat.id)) {
        seenKnown = true;
      } else if (!_removed.containsKey(chat.id)) {
        (seenKnown ? older : newest).add(chat.id);
      }
    }
    _order = [...newest, ..._order.where(byId.containsKey), ...older];

    if (openId != null && _order.indexOf(openId) >= capacity) {
      _order
        ..remove(openId)
        ..insert(0, openId);
    }
    return [for (final id in _order) byId[id]!];
  }

  /// Takes [chat] out until it gets a new message or is opened.
  void remove(Conversation chat) {
    _removed
      ..removeWhere((id, _) => !_existing.contains(id))
      ..[chat.id] = chat.latestMessageId;
    _order = [..._order.where((id) => id != chat.id)];
    _save();
  }

  /// Forgets all chats, also the ones that were taken out.
  void clear() {
    reset();
    _existing = const {};
    _removed.clear();
    _save();
  }

  void _takeBack(Map<String, Conversation> chats, {required String? opened}) {
    final before = _removed.length;
    _removed.removeWhere((id, latestMessageId) {
      final chat = chats[id];
      return id == opened ||
          chat != null && chat.latestMessageId != latestMessageId;
    });
    if (_removed.length != before) _save();
  }

  void _save() => _repository.save(Map.of(_removed)).ignore();
}
