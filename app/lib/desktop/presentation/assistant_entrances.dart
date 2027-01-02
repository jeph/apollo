import 'dart:async';

import 'package:apollo/assistant/presentation/assistant_switch_controller.dart';
import 'package:apollo/desktop/domain/status_icon.dart';

/// The ways to the assistant from any app, which exist while it is turned on.
final class AssistantEntrances({
  required final AssistantSwitchController _assistant,
  required final StatusIcon _icon,
  required final Future<void> Function() _openAssistant,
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
    _assistant.addListener(_follow);
    if (_assistant.isOn) _follow();
  }

  void _follow() {
    if (_assistant.isOn) {
      unawaited(_icon.show());
    } else {
      unawaited(_icon.hide());
      unawaited(_stopAssistant());
    }
  }
}
