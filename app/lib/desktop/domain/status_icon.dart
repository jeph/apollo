enum StatusIconChoice { openAssistant, openApp, quit }

/// Apollo's icon among those of the system, as in a Mac's menu bar or the
/// notification area of Windows, with a menu.
abstract interface class StatusIcon() {
  Stream<StatusIconChoice> get choices;

  Future<void> show();

  Future<void> hide();
}
