import 'package:apollo/shared/value_equality.dart';

/// [key] is where a key sits on a keyboard, as USB numbers it, so it means the
/// same on every system. [meta] is Command on a Mac and the Windows key
/// elsewhere. [name] is what the user's keyboard says on [key].
final class const KeyCombination({
  required final int key,
  required final String name,
  final bool control = false,
  final bool alt = false,
  final bool shift = false,
  final bool meta = false,
}) with ValueEquality {
  @override
  List<Object?> get fields => [key, name, control, alt, shift, meta];

  bool get hasModifier => control || alt || shift || meta;

  /// Whether taking these keys away from every app leaves typing and the usual
  /// shortcuts such as Copy alone.
  bool get isFreeInApps {
    if (_isFunctionKey) return true;
    if (key == _space) return control || alt || meta;
    final held = [control, alt, shift, meta].where((isHeld) => isHeld).length;
    return held > 1;
  }

  static const _space = 0x7002c;

  /// F1 to F12 and F13 to F24.
  bool get _isFunctionKey =>
      (key >= 0x7003a && key <= 0x70045) || (key >= 0x70068 && key <= 0x70073);
}

/// A shortcut that works in every app.
abstract interface class GlobalShortcut() {
  Stream<void> get presses;

  /// Replaces the combination claimed before. False when the system or another
  /// app keeps [keys] for itself, and then none is claimed.
  Future<bool> claim(KeyCombination keys);

  Future<void> release();
}

abstract interface class ShortcutRepository() {
  /// Null until the user chooses one.
  Future<KeyCombination?> load();

  Future<void> save(KeyCombination keys);
}
