import 'dart:async';

import 'package:apollo/android_control/domain/android_control_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _enabledKey = 'apollo.android_control.enabled';

final class SharedPreferencesAndroidControlPreferences(
  final SharedPreferencesAsync _preferences,
) implements AndroidControlPreferencesRepository {
  final _changes = StreamController<void>.broadcast();

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<bool> isEnabled() async =>
      await _preferences.getBool(_enabledKey) ?? false;

  @override
  Future<void> setEnabled({required bool enabled}) async {
    await _preferences.setBool(_enabledKey, enabled);
    _changes.add(null);
  }
}
