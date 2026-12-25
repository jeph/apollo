import 'package:apollo/assistant/domain/assistant_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _screenAccessKey = 'apollo.assistant.screen_access';

final class SharedPreferencesAssistantPreferences
    implements AssistantPreferencesRepository {
  const new(this._preferences);

  final SharedPreferencesAsync _preferences;

  @override
  Future<bool> maySeeScreen() async =>
      await _preferences.getBool(_screenAccessKey) ?? true;

  @override
  Future<void> setMaySeeScreen({required bool allowed}) =>
      _preferences.setBool(_screenAccessKey, allowed);
}
