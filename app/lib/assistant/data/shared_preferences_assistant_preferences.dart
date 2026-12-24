import 'package:apollo/assistant/domain/assistant_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _screenAccessKey = 'apollo.assistant.screen_access';
const _sendWhenQuietKey = 'apollo.assistant.send_when_quiet';
const _readAloudKey = 'apollo.assistant.read_aloud';
const _voiceKey = 'apollo.assistant.voice';

final class SharedPreferencesAssistantPreferences
    implements AssistantPreferencesRepository {
  const new(this._preferences);

  final SharedPreferencesAsync _preferences;

  @override
  Future<AssistantPreferences> load() async => (
    screenAccess:
        await _preferences.getBool(_screenAccessKey) ??
        defaultAssistantPreferences.screenAccess,
    sendWhenQuiet:
        await _preferences.getBool(_sendWhenQuietKey) ??
        defaultAssistantPreferences.sendWhenQuiet,
    readAloud:
        await _preferences.getBool(_readAloudKey) ??
        defaultAssistantPreferences.readAloud,
    voice: await _preferences.getString(_voiceKey),
  );

  @override
  Future<void> save(AssistantPreferences preferences) async {
    await _preferences.setBool(_screenAccessKey, preferences.screenAccess);
    await _preferences.setBool(_sendWhenQuietKey, preferences.sendWhenQuiet);
    await _preferences.setBool(_readAloudKey, preferences.readAloud);
    if (preferences.voice case final voice?) {
      await _preferences.setString(_voiceKey, voice);
    } else {
      await _preferences.remove(_voiceKey);
    }
  }
}
