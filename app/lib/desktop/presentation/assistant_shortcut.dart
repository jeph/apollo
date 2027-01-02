import 'dart:async';

import 'package:apollo/desktop/domain/global_shortcut.dart';
import 'package:flutter/foundation.dart';

/// The shortcut for the assistant, which the user can change.
final class AssistantShortcut({
  required final GlobalShortcut _system,
  required final ShortcutRepository _repository,
  required final KeyCombination usual,
}) extends ChangeNotifier {
  late KeyCombination _keys = usual;
  bool _isOn = false;
  bool _isRefused = false;

  KeyCombination get keys => _keys;

  /// Whether the system or another app keeps the shortcut for itself.
  bool get isRefused => _isRefused;

  Stream<void> get presses => _system.presses;

  Future<void> load() async => _keys = await _repository.load() ?? usual;

  Future<void> turn({required bool on}) async {
    _isOn = on;
    if (on) return await _claim();
    _setRefused(refused: false);
    await _system.release();
  }

  /// Lets the keys of the shortcut reach Apollo itself until [resume].
  Future<void> pause() => _system.release();

  Future<void> resume() async {
    if (_isOn) await _claim();
  }

  /// Keeps the shortcut as it was, and returns false, when the system refuses
  /// [keys].
  Future<bool> choose(KeyCombination keys) async {
    final isFree = await _system.claim(keys);
    try {
      if (!isFree) return false;
      await _repository.save(keys);
      _keys = keys;
      _isRefused = false;
      notifyListeners();
      return true;
    } finally {
      if (!_isOn) {
        await _system.release();
      } else if (_keys != keys) {
        await _claim();
      }
    }
  }

  Future<void> _claim() async {
    final isClaimed = await _system.claim(_keys);
    _setRefused(refused: !isClaimed && _isOn);
  }

  void _setRefused({required bool refused}) {
    if (_isRefused == refused) return;
    _isRefused = refused;
    notifyListeners();
  }
}
