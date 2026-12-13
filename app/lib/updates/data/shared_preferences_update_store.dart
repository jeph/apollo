import 'dart:convert';

import 'package:apollo/updates/domain/desktop_release.dart';
import 'package:apollo/updates/domain/desktop_updates.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'apollo.updates';

final class SharedPreferencesUpdateStore implements DesktopUpdateStore {
  const new(this._preferences);

  final SharedPreferencesAsync _preferences;

  @override
  Future<DesktopUpdateState?> load() async {
    final saved = await _preferences.getString(_key);
    if (saved == null) return null;
    final Object? state = jsonDecode(saved);
    if (state is! Map<String, Object?>) return null;
    final installed = state['installed'];
    if (installed is! String) return null;
    DateTime? time(String key) => switch (state[key]) {
      final int millis => DateTime.fromMillisecondsSinceEpoch(millis),
      _ => null,
    };
    final release = switch (state['release']) {
      {
        'version': final String version,
        'size': final int size,
        'digest': final String digest,
        'notes': final String notes,
      } =>
        DesktopRelease(
          version: version,
          size: size,
          digest: digest,
          notes: notes,
        ),
      _ => null,
    };
    return (
      installed: installed,
      checks: state['checks'] != false,
      downloads: state['downloads'] == true,
      checked: time('checked'),
      attempt: time('attempt'),
      manual: time('manual'),
      release: release,
    );
  }

  @override
  Future<void> save(DesktopUpdateState state) => _preferences.setString(
    _key,
    jsonEncode({
      'checks': state.checks,
      'downloads': state.downloads,
      'installed': state.installed,
      'checked': state.checked?.millisecondsSinceEpoch,
      'attempt': state.attempt?.millisecondsSinceEpoch,
      'manual': state.manual?.millisecondsSinceEpoch,
      if (state.release case final release?)
        'release': {
          'version': release.version,
          'size': release.size,
          'digest': release.digest,
          'notes': release.notes,
        },
    }),
  );

  @override
  Future<String?> lastAnnouncement() =>
      _preferences.getString('$_key.announced');

  @override
  Future<void> announce(String version) =>
      _preferences.setString('$_key.announced', version);
}
