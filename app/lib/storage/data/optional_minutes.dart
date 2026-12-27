import 'package:shared_preferences/shared_preferences.dart';

const _never = -1;

/// Keeps how long to wait in whole minutes, where null means forever.
extension OptionalMinutes on SharedPreferencesAsync {
  Future<Duration?> getMinutes(String key, {required Duration? usual}) async =>
      switch (await getInt(key)) {
        null => usual,
        _never => null,
        final minutes => Duration(minutes: minutes),
      };

  Future<void> setMinutes(String key, Duration? time) =>
      setInt(key, time?.inMinutes ?? _never);
}
