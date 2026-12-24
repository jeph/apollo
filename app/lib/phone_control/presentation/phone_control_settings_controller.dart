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
  loadChoice,
  saveChoice,
  turnOnScreen,
  openAccessibilitySettings,
  openAppInfo,
}

final class PhoneControlSettingsController extends ChangeNotifier {
  new(this._ports, {required this._saveScreenOn}) {
    _changes = _ports.platform.changes.listen((_) => unawaited(refresh()));
  }

  final PhoneControlSettingsPorts _ports;
  final Future<void> Function() _saveScreenOn;
  late final StreamSubscription<void> _changes;
  final _latest = <PhoneControlRequest, Object>{};
  final _errors = <PhoneControlRequest, String>{};
  PhoneControlState? _state;
  bool? _isTurnedOn;
  bool _saving = false;
  bool _disposed = false;

  PhoneControlState? get state => _state;

  /// What the user chose, or null until it is loaded.
  bool? get isTurnedOn => _isTurnedOn;

  bool get needsService => (_isTurnedOn ?? false) && !(_state?.enabled ?? true);

  String? errorOf(PhoneControlRequest request) => _errors[request];

  Future<void> refresh() async {
    await _run(
      PhoneControlRequest.loadState,
      _ports.platform.state,
      onDone: (state) => _state = state,
      failure: 'Couldn’t check Android’s settings. Try again.',
    );
    if (!(_state?.supported ?? false) || _isTurnedOn != null) return;
    await _run(
      PhoneControlRequest.loadChoice,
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
    PhoneControlRequest.turnOnScreen,
    _saveScreenOn,
    failure: 'Couldn’t turn on “Hermes can see my screen”. Try again.',
  );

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

  Future<void> _save({required bool enabled}) async {
    if (_saving) return;
    _saving = true;
    await _run(
      PhoneControlRequest.saveChoice,
      () => _ports.preferences.setEnabled(enabled: enabled),
      onDone: (_) => _isTurnedOn = enabled,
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
