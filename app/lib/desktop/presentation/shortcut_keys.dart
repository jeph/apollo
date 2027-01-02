import 'package:apollo/desktop/domain/global_shortcut.dart';
import 'package:apollo/shared/keyboard.dart';
import 'package:flutter/services.dart';

String describeKeys(KeyCombination keys) => [
  if (usesCommandKey) ...[
    if (keys.control) '⌃',
    if (keys.shift) '⇧',
    if (keys.alt) '⌥',
    if (keys.meta) '⌘',
  ] else ...[
    if (keys.control) 'Ctrl+',
    if (keys.shift) 'Shift+',
    if (keys.alt) 'Alt+',
    if (keys.meta) 'Win+',
  ],
  keys.name,
].join();

/// The combination that is held when [event] comes, or null while only
/// modifiers are held.
KeyCombination? heldKeys(KeyEvent event) {
  final held = HardwareKeyboard.instance;
  if (_modifiers.contains(event.physicalKey)) return null;
  return KeyCombination(
    key: event.physicalKey.usbHidUsage,
    name: switch (event.logicalKey.keyLabel) {
      ' ' => 'Space',
      final label when label.length == 1 => label.toUpperCase(),
      final label => label,
    },
    control: held.isControlPressed,
    alt: held.isAltPressed,
    shift: held.isShiftPressed,
    meta: held.isMetaPressed,
  );
}

final Set<PhysicalKeyboardKey> _modifiers = {
  PhysicalKeyboardKey.controlLeft,
  PhysicalKeyboardKey.controlRight,
  PhysicalKeyboardKey.altLeft,
  PhysicalKeyboardKey.altRight,
  PhysicalKeyboardKey.shiftLeft,
  PhysicalKeyboardKey.shiftRight,
  PhysicalKeyboardKey.metaLeft,
  PhysicalKeyboardKey.metaRight,
  PhysicalKeyboardKey.capsLock,
  PhysicalKeyboardKey.fn,
};
