abstract interface class AndroidControlPreferencesRepository() {
  /// Fires after a preference was saved.
  Stream<void> get changes;

  /// Whether the user lets Hermes control the device.
  Future<bool> isEnabled();

  Future<void> setEnabled({required bool enabled});
}
