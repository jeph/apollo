import 'package:apollo/assistant/domain/auto_dismiss.dart';
import 'package:apollo/storage/data/optional_minutes.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _minutesKey = 'apollo.assistant.auto_dismiss_minutes';

final class const SharedPreferencesAutoDismiss(
  final SharedPreferencesAsync _preferences,
) implements AutoDismissRepository {
  @override
  Future<Duration?> load() => _preferences.getMinutes(_minutesKey, usual: null);

  @override
  Future<void> save(Duration? after) =>
      _preferences.setMinutes(_minutesKey, after);
}
