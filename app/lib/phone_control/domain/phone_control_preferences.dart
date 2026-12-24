/// `confirmSensitive` asks before Hermes sends, buys or deletes something.
typedef PhoneControlPreferences = ({bool enabled, bool confirmSensitive});

const PhoneControlPreferences defaultPhoneControlPreferences = (
  enabled: false,
  confirmSensitive: true,
);

abstract interface class PhoneControlPreferencesRepository {
  /// Fires after preferences were saved.
  Stream<void> get changes;

  Future<PhoneControlPreferences> load();

  Future<void> save(PhoneControlPreferences preferences);
}
