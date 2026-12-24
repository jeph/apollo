import 'dart:async';

import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:apollo/phone_control/domain/phone_control_preferences.dart';
import 'package:flutter/foundation.dart';

typedef PhoneControlSettingsPorts = ({
  PhoneControlPlatform platform,
  PhoneControlPreferencesRepository preferences,
});

enum PhoneControlRequest {
  loadState,
  loadPreferences,
  loadApps,
  saveEnabled,
  saveConfirmSensitive,
  turnOnScreen,
  openAccessibilitySettings,
  openAppInfo,
  forgetApp,
}

typedef _RequestKey = (PhoneControlRequest, String?);

final class PhoneControlSettingsController extends ChangeNotifier {
  new(this._ports, {required this._saveScreenOn}) {
    _changes = _ports.platform.changes.listen((_) => unawaited(refresh()));
  }

  final PhoneControlSettingsPorts _ports;
  final Future<void> Function() _saveScreenOn;
  late final StreamSubscription<void> _changes;
  final _latest = <_RequestKey, Object>{};
  final _errors = <_RequestKey, String>{};
  PhoneControlState? _state;
  PhoneControlPreferences? _preferences;
  List<AllowedApp>? _apps;
  bool _saving = false;
  bool _disposed = false;

  PhoneControlState? get state => _state;
  PhoneControlPreferences? get preferences => _preferences;
  List<AllowedApp>? get apps => _apps;

  bool get needsService =>
      (_preferences?.enabled ?? false) && !(_state?.enabled ?? true);

  String? errorOf(PhoneControlRequest request, {String? package}) =>
      _errors[(request, package)];

  Future<void> refresh() async {
    await _run(
      PhoneControlRequest.loadState,
      _ports.platform.state,
      onDone: (state) => _state = state,
      failure: 'Couldn’t check Android’s settings. Try again.',
    );
    if (!(_state?.supported ?? false)) return;
    await [_loadApps(), if (_preferences == null) _loadPreferences()].wait;
  }

  Future<void> turnOn({required bool withScreen}) async {
    await _save(PhoneControlRequest.saveEnabled, (
      enabled: true,
      confirmSensitive: _preferences!.confirmSensitive,
    ));
    if (!_preferences!.enabled) return;
    if (withScreen) await turnOnScreen();
    if (needsService) await openAccessibilitySettings();
  }

  Future<void> turnOnScreen() => _run(
    PhoneControlRequest.turnOnScreen,
    _saveScreenOn,
    failure: 'Couldn’t turn on “Hermes can see my screen”. Try again.',
  );

  Future<void> turnOff() => _save(PhoneControlRequest.saveEnabled, (
    enabled: false,
    confirmSensitive: _preferences!.confirmSensitive,
  ));

  Future<void> toggleConfirmSensitive() =>
      _save(PhoneControlRequest.saveConfirmSensitive, (
        enabled: _preferences!.enabled,
        confirmSensitive: !_preferences!.confirmSensitive,
      ));

  Future<void> openAccessibilitySettings() => _run(
    PhoneControlRequest.openAccessibilitySettings,
    _ports.platform.openAccessibilitySettings,
    failure:
        'Couldn’t open Android’s settings. Open them yourself and look for '
        'Apollo under Accessibility.',
  );

  Future<void> openAppInfo() => _run(
    PhoneControlRequest.openAppInfo,
    _ports.platform.openAppInfo,
    failure:
        'Couldn’t open App info. Open Android’s settings yourself and look '
        'for Apollo under Apps.',
  );

  Future<void> forgetApp(String package) => _run(
    PhoneControlRequest.forgetApp,
    package: package,
    () => _ports.platform.forgetApp(package),
    onDone: (_) {
      _apps = [
        for (final app in _apps!)
          if (app.package != package) app,
      ];
      unawaited(_loadApps());
    },
    failure: 'Couldn’t remove this app. Try again.',
  );

  Future<void> _loadApps() => _run(
    PhoneControlRequest.loadApps,
    _ports.platform.allowedApps,
    onDone: (apps) => _apps = apps,
    failure: 'Couldn’t load these apps. Try again.',
  );

  Future<void> _loadPreferences() => _run(
    PhoneControlRequest.loadPreferences,
    _ports.preferences.load,
    onDone: (preferences) => _preferences = preferences,
    failure: 'Couldn’t load this setting. Try again.',
  );

  Future<void> _save(
    PhoneControlRequest request,
    PhoneControlPreferences next,
  ) async {
    if (_saving) return;
    _saving = true;
    await _run(
      request,
      () => _ports.preferences.save(next),
      onDone: (_) => _preferences = next,
      failure: 'Couldn’t save this setting. Try again.',
    );
    _saving = false;
  }

  /// Only the newest run of a request counts, so a slow answer never replaces
  /// a later one.
  Future<void> _run<T>(
    PhoneControlRequest request,
    Future<T> Function() action, {
    required String failure,
    void Function(T result)? onDone,
    String? package,
  }) async {
    final key = (request, package);
    final run = _latest[key] = Object();
    bool isObsolete() => _disposed || _latest[key] != run;
    try {
      final result = await action();
      if (isObsolete()) return;
      _errors.remove(key);
      onDone?.call(result);
    } on Exception {
      if (isObsolete()) return;
      _errors[key] = failure;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_changes.cancel());
    super.dispose();
  }
}
