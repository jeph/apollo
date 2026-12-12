import 'dart:async';

import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';

final class PushService {
  new({
    required this._messaging,
    required this._client,
    required this._unregister,
    required this._saveDevice,
    required this._enabledDevice,
  });

  final PushMessaging _messaging;
  final ChatGatewayClient _client;
  final Future<void> Function(PairedGateway) _unregister;
  final Future<void> Function(String?) _saveDevice;
  String? _enabledDevice;
  StreamSubscription<String?>? _registrations;
  StreamSubscription<String>? _opened;
  StreamSubscription<ChatGatewayConnectionState>? _connections;
  Future<void> _sending = Future.value();
  int _session = 0;
  bool _authorized = false;
  String? _token;
  int _revision = 0;
  int _tap = 0;
  int _permissionCheck = 0;
  static const _timeout = Duration(seconds: 5);

  Future<bool> allow(PairedGateway gateway) async {
    try {
      if (!await _messaging.requestPermission()) return false;
      await _saveDevice(gateway.deviceId);
      _enabledDevice = gateway.deviceId;
      return true;
    } on MessagingUnavailable {
      return false;
    }
  }

  void attach(PairedGateway gateway, void Function(String) navigate) {
    if (_enabledDevice != gateway.deviceId || _connections != null) return;
    final session = _session;
    _opened = _messaging.opened.listen((id) {
      _tap++;
      navigate(id);
    });
    unawaited(_openInitial(session, navigate));
    _registrations = _messaging.registrations.listen((token) {
      if (!_authorized) return;
      _token = token;
      _publish();
    });
    _connections = _client.connectionStates.distinct().listen((state) {
      if (state == ChatGatewayConnectionState.connected) unawaited(refresh());
    });
    if (_client.connectionState == ChatGatewayConnectionState.connected) {
      unawaited(refresh());
    }
  }

  Future<void> _openInitial(int session, void Function(String) navigate) async {
    final tap = _tap;
    try {
      final id = await _messaging.initialDestination();
      if (id != null && session == _session && tap == _tap) navigate(id);
    } on MessagingUnavailable {
      return;
    }
  }

  Future<void> refresh() async {
    if (_connections == null) return;
    final session = _session;
    try {
      final check = ++_permissionCheck;
      final allowed = await _messaging.isEnabled();
      if (session != _session || check != _permissionCheck) return;
      _authorized = allowed;
      if (!allowed) {
        _token = null;
        _publish();
        await _messaging.disable();
        return;
      }
      if (_token != null) _publish();
      await _messaging.register();
    } on MessagingUnavailable {
      return;
    }
  }

  void _publish() {
    final revision = ++_revision;
    _sending = _sending.then((_) async {
      if (revision != _revision ||
          _client.connectionState != ChatGatewayConnectionState.connected) {
        return;
      }
      try {
        await _client.setPushToken(token: _token).timeout(_timeout);
      } on TimeoutException {
        return;
      } on ChatException {
        return;
      }
    });
  }

  void detach() {
    _session++;
    _revision++;
    _authorized = false;
    _token = null;
    unawaited(_opened?.cancel());
    unawaited(_registrations?.cancel());
    unawaited(_connections?.cancel());
    _opened = null;
    _registrations = null;
    _connections = null;
  }

  Future<void> forget(PairedGateway gateway) async {
    if (_enabledDevice != gateway.deviceId) return;
    detach();
    _enabledDevice = null;
    try {
      await Future.wait([_retire(), _clearRemote(gateway)]).timeout(_timeout);
    } on TimeoutException {
      return;
    }
  }

  Future<void> _clearRemote(PairedGateway gateway) async {
    await _sending;
    try {
      await _unregister(gateway);
    } on ChatException {
      return;
    }
  }

  Future<void> _retire() async {
    try {
      await Future.wait([_saveDevice(null), _messaging.disable()]);
    } on MessagingUnavailable {
      return;
    }
  }
}
