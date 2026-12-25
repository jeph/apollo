import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/appearance/domain/appearance_preference_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

const appearanceModePreferenceKey = 'apollo.appearance_mode';

final class const SharedPreferencesAppearanceRepository({
  required final SharedPreferencesAsync _preferences,
}) implements AppearancePreferenceRepository {
  @override
  Future<AppearanceMode> load() async {
    final stored = await _preferences.getString(appearanceModePreferenceKey);
    return AppearanceMode.values.asNameMap()[stored] ?? defaultAppearanceMode;
  }

  @override
  Future<void> save(AppearanceMode mode) {
    return _preferences.setString(appearanceModePreferenceKey, mode.name);
  }
}
