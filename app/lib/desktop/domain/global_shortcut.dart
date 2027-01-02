import 'package:apollo/shared/value_equality.dart';

/// [key] is where a key sits on a keyboard, as USB numbers it, so it means the
/// same on every system. [meta] is Command on a Mac and the Windows key
/// elsewhere.
final class const KeyCombination({
  required final int key,
  final bool control = false,
  final bool alt = false,
  final bool shift = false,
  final bool meta = false,
}) with ValueEquality {
  @override
  List<Object?> get fields => [key, control, alt, shift, meta];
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
