import 'dart:async';

import 'package:apollo/assistant/presentation/assistant_switch_controller.dart';
import 'package:apollo/desktop/domain/status_icon.dart';
import 'package:apollo/desktop/presentation/assistant_shortcut.dart';
import 'package:apollo/live/domain/call_kind.dart';
import 'package:flutter/foundation.dart';

/// The ways to the assistant from any app, which exist while it is turned on.
final class AssistantEntrances({
  required final AssistantSwitchController _assistant,
  required final StatusIcon _icon,
  required final AssistantShortcut _shortcut,

  /// The one that is on.
  required final ValueListenable<CallKind?> _call,
  required final Future<void> Function() _hangUp,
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
        StatusIconChoice.hangUp => _hangUp(),
        StatusIconChoice.openAssistant => _openAssistant(),
        StatusIconChoice.openApp => _openApp(),
        StatusIconChoice.quit => _quit(),
      }),
    );
    _shortcut.presses.listen((_) => unawaited(_toggleAssistant()));
    _assistant.addListener(_follow);
    _call.addListener(_showIcon);
    if (_assistant.isOn) _follow();
  }

  void _follow() {
    unawaited(_shortcut.turn(on: _assistant.isOn));
    if (_assistant.isOn) return _showIcon();
    unawaited(_icon.hide());
    unawaited(_stopAssistant());
  }

  void _showIcon() {
    if (_assistant.isOn) unawaited(_icon.show(call: _call.value));
  }
}
