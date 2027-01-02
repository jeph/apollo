/// Whether the user turned the assistant on. Only where the system itself has
/// no setting for that.
abstract interface class AssistantSwitchRepository() {
  Future<bool> isOn();

  Future<void> setOn({required bool on});
}
