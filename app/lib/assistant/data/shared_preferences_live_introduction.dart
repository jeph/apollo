import 'package:apollo/assistant/domain/live_introduction.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _acceptedKey = 'apollo.live.introduced';

final class SharedPreferencesLiveIntroduction
    implements LiveIntroductionRepository {
  const new(this._preferences);

  final SharedPreferencesAsync _preferences;

  @override
  Future<bool> wasAccepted() async =>
      await _preferences.getBool(_acceptedKey) ?? false;

  @override
  Future<void> accept() => _preferences.setBool(_acceptedKey, true);
}
