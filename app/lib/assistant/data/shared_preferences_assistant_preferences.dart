import 'package:apollo/assistant/domain/assistant_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _screenAccessKey = 'apollo.assistant.screen_access';
const _readAloudKey = 'apollo.assistant.read_aloud';

final class SharedPreferencesAssistantPreferences
    implements AssistantPreferencesRepository {
  const new(this._preferences);

  final SharedPreferencesAsync _preferences;

  @override
  Future<AssistantPreferences> load() async => (
    screenAccess:
        await _preferences.getBool(_screenAccessKey) ??
        defaultAssistantPreferences.screenAccess,
    readAloud:
        await _preferences.getBool(_readAloudKey) ??
        defaultAssistantPreferences.readAloud,
  );

  @override
  Future<void> save(AssistantPreferences preferences) async {
    await _preferences.setBool(_screenAccessKey, preferences.screenAccess);
    await _preferences.setBool(_readAloudKey, preferences.readAloud);
  }
}
