/// `voice` is the id of the voice that reads replies, or null to let the phone
/// pick one.
typedef AssistantPreferences = ({
  bool screenAccess,
  bool sendWhenQuiet,
  bool readAloud,
  String? voice,
});

const AssistantPreferences defaultAssistantPreferences = (
  screenAccess: true,
  sendWhenQuiet: false,
  readAloud: false,
  voice: null,
);

abstract interface class AssistantPreferencesRepository {
  Future<AssistantPreferences> load();

  Future<void> save(AssistantPreferences preferences);
}
