import 'dart:async';

import 'package:apollo/android_control/domain/android_control.dart';
import 'package:apollo/android_control/domain/android_control_preferences.dart';
import 'package:flutter/foundation.dart';

typedef AndroidControlSettingsPorts = ({
  AndroidControlPlatform platform,
  AndroidControlPreferencesRepository preferences,
});

enum AndroidControlRequest {
  loadState,
  loadChoice,
  saveChoice,
  turnOnScreen,
  openAccessibilitySettings,
  openAppInfo,
}

final class AndroidControlSettingsController(
  final AndroidControlSettingsPorts _ports, {
  required final Future<void> Function() _saveScreenOn,
}) extends ChangeNotifier {
  this {
    _changes = _ports.platform.changes.listen((_) => unawaited(refresh()));
  }

  late final StreamSubscription<void> _changes;
  final _latest = <AndroidControlRequest, Object>{};
  final _errors = <AndroidControlRequest, String>{};
  AndroidControlState? _state;
  bool? _isTurnedOn;
  bool _saving = false;
  bool _disposed = false;

  AndroidControlState? get state => _state;

  /// What the user chose, or null until it is loaded.
  bool? get isTurnedOn => _isTurnedOn;

  bool get needsService => (_isTurnedOn ?? false) && !(_state?.enabled ?? true);

  String? errorOf(AndroidControlRequest request) => _errors[request];

  Future<void> refresh() async {
    await _run(
      AndroidControlRequest.loadState,
      _ports.platform.state,
      onDone: (state) => _state = state,
      failure: 'Couldn’t check Android’s settings. Try again.',
    );
    if (_state == null || _isTurnedOn != null) return;
    await _run(
      AndroidControlRequest.loadChoice,
      _ports.preferences.isEnabled,
      onDone: (enabled) => _isTurnedOn = enabled,
      failure: 'Couldn’t load this setting. Try again.',
    );
  }

  Future<void> turnOn({required bool withScreen}) async {
    await _save(enabled: true);
    if (!_isTurnedOn!) return;
    if (withScreen) await turnOnScreen();
    if (needsService) await openAccessibilitySettings();
  }

  Future<void> turnOff() => _save(enabled: false);

  Future<void> turnOnScreen() => _run(
    AndroidControlRequest.turnOnScreen,
    _saveScreenOn,
    failure: 'Couldn’t turn on “Hermes can see my screen”. Try again.',
  );

  Future<void> openAccessibilitySettings() => _run(
    AndroidControlRequest.openAccessibilitySettings,
    _ports.platform.openAccessibilitySettings,
    failure:
        'Couldn’t open Android’s settings. Open them yourself and look for '
        'Apollo under Accessibility.',
  );

  Future<void> openAppInfo() => _run(
    AndroidControlRequest.openAppInfo,
    _ports.platform.openAppInfo,
    failure:
        'Couldn’t open App info. Open Android’s settings yourself and look '
        'for Apollo under Apps.',
  );

  Future<void> _save({required bool enabled}) async {
    if (_saving) return;
    _saving = true;
    await _run(
      AndroidControlRequest.saveChoice,
      () => _ports.preferences.setEnabled(enabled: enabled),
      onDone: (_) => _isTurnedOn = enabled,
      failure: 'Couldn’t save this setting. Try again.',
    );
    _saving = false;
  }

  /// Only the newest run of a request counts, so a slow answer never replaces
  /// a later one.
  Future<void> _run<T>(
    AndroidControlRequest request,
    Future<T> Function() action, {
    required String failure,
    void Function(T result)? onDone,
  }) async {
    final run = _latest[request] = Object();
    bool isObsolete() => _disposed || _latest[request] != run;
    try {
      final result = await action();
      if (isObsolete()) return;
      _errors.remove(request);
      onDone?.call(result);
    } on Exception {
      if (isObsolete()) return;
      _errors[request] = failure;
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
