import 'dart:async';

import 'package:apollo/notifications/domain/push_binding.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';

final class PushState {
  const new({
    this.pairing,
    this.active,
    this.retired,
    this.cleanupPending = false,
  });

  final String? pairing;
  final String? active;
  final String? retired;
  final bool cleanupPending;

  String? get enabledPairing =>
      !cleanupPending && active != null ? pairing : null;
}

final class PushInstallation {
  new({
    required this._state,
    required this._save,
    required this.messaging,
    required this.binding,
  });

  final PushMessaging messaging;
  final PushBinding binding;
  final Future<void> Function(PushState) _save;
  final _writes = _Queue();
  final _firebase = _Queue();
  PushState _state;
  PushState? _saved;

  String? get pairing => _state.pairing;
  String? get enabledPairing => _state.enabledPairing;
  bool get cleanupPending => _state.cleanupPending;
  bool get needsRetirement =>
      _state.active != null || messaging.autoInitEnabled;

  Future<void> _update(PushState value) {
    _state = value;
    return _writes.run(() async {
      if (_saved == value) return;
      await _save(value);
      _saved = value;
    });
  }

  Future<void> allow(String pairing) => _update(
    PushState(
      pairing: pairing,
      retired: _state.retired,
      cleanupPending: cleanupPending,
    ),
  );

  Future<void> retire({required bool forget}) async {
    await _update(
      PushState(
        pairing: forget ? null : pairing,
        retired: _state.active ?? _state.retired,
        cleanupPending: true,
      ),
    );
    await messaging.clearNotifications();
  }

  Future<void> cleanup() => _firebase.run(() async {
    if (!cleanupPending) return;
    await _update(_state);
    await messaging.disable();
    await _update(PushState(pairing: pairing, retired: _state.retired));
  });

  Future<String?> register(String expectedPairing) => _firebase.run(() async {
    bool current() => !cleanupPending && pairing == expectedPairing;
    if (!current()) return null;
    final fid = await messaging.installationId();
    if (!validInstallationId(fid)) throw const MessagingUnavailable();
    final fingerprint = await binding.installation(fid);
    if (!current()) return null;
    if (fingerprint == _state.retired) {
      await retire(forget: false);
      throw const MessagingUnavailable();
    }
    if (fingerprint != _state.active || _saved != _state) {
      await _update(
        PushState(
          pairing: pairing,
          active: fingerprint,
          retired: _state.retired,
        ),
      );
    }
    if (!current()) return null;
    await messaging.register();
    if (!current()) return null;
    if (fid != await messaging.installationId()) {
      throw const MessagingUnavailable();
    }
    return current() ? fid : null;
  });

  Future<bool> matches(String fid) => _firebase.run(() async {
    if (enabledPairing == null) return false;
    return fid == await messaging.installationId();
  });
}

final class _Queue {
  Future<void> _tail = Future.value();

  Future<T> run<T>(Future<T> Function() action) async {
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    await previous;
    try {
      return await action();
    } finally {
      done.complete();
    }
  }
}
