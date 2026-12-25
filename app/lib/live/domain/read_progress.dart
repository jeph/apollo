import 'dart:collection';

/// How far a chat counts as read when only some of its messages were told. The
/// app keeps one position for this, so it stops before the first message the
/// user doesn't know.
final class ReadProgress() {
  final _isKnown = SplayTreeMap<int, bool>();
  final _seen = <int>{};

  void add(int messageId, {required bool isKnown}) {
    if (_seen.add(messageId)) _isKnown[messageId] = isKnown;
  }

  void markKnown(int messageId) {
    if (_isKnown.containsKey(messageId)) _isKnown[messageId] = true;
  }

  /// Returns the messages the user didn't know before.
  List<int> markReadThrough(int messageId) {
    final unknown = [
      for (final MapEntry(key: id, value: isKnown) in _isKnown.entries)
        if (id <= messageId && !isKnown) id,
    ];
    _isKnown.removeWhere((id, _) => id <= messageId);
    return unknown;
  }

  /// The new position, or null when it hasn't moved.
  int? advance() {
    int? position;
    while (_isKnown.isNotEmpty && _isKnown[_isKnown.firstKey()]!) {
      position = _isKnown.firstKey();
      _isKnown.remove(position);
    }
    return position;
  }
}
