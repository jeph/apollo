abstract interface class PhoneControlPreferencesRepository() {
  /// Fires after a preference was saved.
  Stream<void> get changes;

  /// Whether the user lets Hermes control the phone.
  Future<bool> isEnabled();

  Future<void> setEnabled({required bool enabled});
}
