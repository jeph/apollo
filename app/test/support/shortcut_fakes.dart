import 'dart:async';

import 'package:apollo/desktop/domain/global_shortcut.dart';

final class FakeGlobalShortcut() implements GlobalShortcut {
  final pressed = StreamController<void>.broadcast(sync: true);
  final taken = <KeyCombination>{};
  KeyCombination? claimed;

  @override
  Stream<void> get presses => pressed.stream;

  @override
  Future<bool> claim(KeyCombination keys) async {
    final isFree = !taken.contains(keys);
    claimed = isFree ? keys : null;
    return isFree;
  }

  @override
  Future<void> release() async => claimed = null;
}

final class MemoryShortcutRepository() implements ShortcutRepository {
  KeyCombination? keys;
  bool fails = false;

  @override
  Future<KeyCombination?> load() async => keys;

  @override
  Future<void> save(KeyCombination keys) async {
    if (fails) throw const FormatException();
    this.keys = keys;
  }
}
