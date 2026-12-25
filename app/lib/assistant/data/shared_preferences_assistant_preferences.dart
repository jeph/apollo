import 'package:apollo/assistant/domain/assistant_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _screenAccessKey = 'apollo.assistant.screen_access';

final class const SharedPreferencesAssistantPreferences(
  final SharedPreferencesAsync _preferences,
) implements AssistantPreferencesRepository {
  @override
  Future<bool> maySeeScreen() async =>
      await _preferences.getBool(_screenAccessKey) ?? true;

  @override
  Future<void> setMaySeeScreen({required bool allowed}) =>
      _preferences.setBool(_screenAccessKey, allowed);
}
