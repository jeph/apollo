import 'dart:async';

import 'package:apollo/assistant/presentation/assistant_switch_controller.dart';
import 'package:apollo/desktop/domain/global_shortcut.dart';
import 'package:apollo/desktop/domain/status_icon.dart';
import 'package:flutter/foundation.dart';

/// The ways to the assistant from any app, which exist while it is turned on.
final class AssistantEntrances({
  required final AssistantSwitchController _assistant,
  required final StatusIcon _icon,
  required final GlobalShortcut _shortcut,
  required final KeyCombination _keys,
  required final Future<void> Function() _openAssistant,
  required final Future<void> Function() _toggleAssistant,
  required final Future<void> Function() _openApp,
  required final Future<void> Function() _quit,

  /// Ends whatever the assistant still does when it is turned off.
  required final Future<void> Function() _stopAssistant,
}) {
  this {
    _icon.choices.listen(
      (choice) => unawaited(switch (choice) {
        StatusIconChoice.openAssistant => _openAssistant(),
        StatusIconChoice.openApp => _openApp(),
        StatusIconChoice.quit => _quit(),
      }),
    );
    _shortcut.presses.listen((_) => unawaited(_toggleAssistant()));
    _assistant.addListener(_follow);
    if (_assistant.isOn) _follow();
  }

  final ValueNotifier<bool> _isShortcutRefused = ValueNotifier(false);

  /// Whether the system or another app keeps the shortcut for itself.
  ValueListenable<bool> get isShortcutRefused => _isShortcutRefused;

  void _follow() {
    if (_assistant.isOn) {
      unawaited(_icon.show());
      unawaited(_claimShortcut());
    } else {
      unawaited(_icon.hide());
      unawaited(_shortcut.release());
      _isShortcutRefused.value = false;
      unawaited(_stopAssistant());
    }
  }

  Future<void> _claimShortcut() async {
    final isClaimed = await _shortcut.claim(_keys);
    _isShortcutRefused.value = !isClaimed && _assistant.isOn;
  }
}
