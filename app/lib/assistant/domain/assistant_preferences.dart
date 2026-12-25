abstract interface class AssistantPreferencesRepository() {
  /// Whether Hermes may look at the screen for what was asked here.
  Future<bool> maySeeScreen();

  Future<void> setMaySeeScreen({required bool allowed});
}
