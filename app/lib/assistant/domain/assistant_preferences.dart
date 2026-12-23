typedef AssistantPreferences = ({bool screenAccess, bool readAloud});

const AssistantPreferences defaultAssistantPreferences = (
  screenAccess: true,
  readAloud: true,
);

abstract interface class AssistantPreferencesRepository {
  Future<AssistantPreferences> load();

  Future<void> save(AssistantPreferences preferences);
}
