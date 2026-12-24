import 'dart:async';

import 'package:apollo/phone_control/domain/phone_control_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _enabledKey = 'apollo.phone_control.enabled';
const _confirmSensitiveKey = 'apollo.phone_control.confirm_sensitive';

final class SharedPreferencesPhoneControlPreferences
    implements PhoneControlPreferencesRepository {
  new(this._preferences);

  final SharedPreferencesAsync _preferences;
  final _changes = StreamController<void>.broadcast();

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<PhoneControlPreferences> load() async => (
    enabled:
        await _preferences.getBool(_enabledKey) ??
        defaultPhoneControlPreferences.enabled,
    confirmSensitive:
        await _preferences.getBool(_confirmSensitiveKey) ??
        defaultPhoneControlPreferences.confirmSensitive,
  );

  @override
  Future<void> save(PhoneControlPreferences preferences) async {
    await _preferences.setBool(
      _confirmSensitiveKey,
      preferences.confirmSensitive,
    );
    await _preferences.setBool(_enabledKey, preferences.enabled);
    _changes.add(null);
  }
}
