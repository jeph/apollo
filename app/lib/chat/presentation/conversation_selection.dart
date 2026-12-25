import 'dart:math' as math;

import 'package:flutter/foundation.dart';

enum ConversationDeletion { none, running, failed }

/// The conversations picked in the list to rename or delete.
final class ConversationSelection() extends ChangeNotifier {
  final Set<String> _ids = {};
  String? _anchor;
  ConversationDeletion _deletion = ConversationDeletion.none;
  bool _isDisposed = false;

  bool get isActive => _ids.isNotEmpty;

  ConversationDeletion get deletion => _deletion;

  bool contains(String id) => _ids.contains(id);

  void add(String id) => _change(() {
    _ids.add(id);
    _anchor = id;
  });

  void toggle(String id) {
    if (!contains(id)) return add(id);
    _change(() => _ids.remove(id));
  }

  void setAll(Iterable<String> ids, {required bool picked}) =>
      _change(() => picked ? _ids.addAll(ids) : _ids.removeAll(ids));

  /// Adds every conversation in [visible] between the last one picked, or
  /// [from] when there is none, and [id].
  void extendTo(String id, {required List<String> visible, String? from}) {
    final end = visible.indexOf(id);
    final start = visible.indexOf(_anchor ?? from ?? id);
    if (start < 0) return add(id);
    _anchor ??= visible[start];
    setAll(
      visible.getRange(math.min(start, end), math.max(start, end) + 1),
      picked: true,
    );
  }

  void retain(Set<String> existing) {
    if (_ids.every(existing.contains)) return;
    _ids.retainAll(existing);
    _notify();
  }

  void clear() {
    if (isActive) _change(_ids.clear);
  }

  void startDeletion(Iterable<String> ids) {
    _ids
      ..clear()
      ..addAll(ids);
    _deletion = ConversationDeletion.running;
    _notify();
  }

  void finishDeletion(Iterable<String> ids, {required Set<String> failed}) {
    _ids
      ..removeAll(ids)
      ..addAll(failed);
    _deletion = failed.isEmpty
        ? ConversationDeletion.none
        : ConversationDeletion.failed;
    _notify();
  }

  void _change(VoidCallback change) {
    change();
    if (_deletion == ConversationDeletion.failed) {
      _deletion = ConversationDeletion.none;
    }
    _notify();
  }

  void _notify() {
    if (_ids.isEmpty) _anchor = null;
    if (!_isDisposed) notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
