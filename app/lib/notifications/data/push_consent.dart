import 'dart:convert';

import 'package:apollo/notifications/domain/push_binding.dart';
import 'package:apollo/notifications/domain/push_installation.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

final class PushConsent {
  const new(this._preferences, this._binding);

  static const _key = 'apollo.push_device';
  final SharedPreferencesAsync _preferences;
  final PushBinding _binding;

  Future<PushState> load({PairedGateway? gateway}) async {
    try {
      final value = await _preferences.getString(_key);
      if (value == null) return const PushState();
      if (gateway != null && value == gateway.deviceId) {
        final pairing = await _binding.pairing(
          gateway.mailboxId,
          gateway.deviceId,
        );
        final state = PushState(pairing: pairing);
        await save(state);
        return state;
      }
      return switch (jsonDecode(value)) {
        {
          'pairing': final String? pairing,
          'active': final String? active,
          'retired': final String? retired,
          'cleanupPending': final bool cleanupPending,
        } =>
          PushState(
            pairing: pairing,
            active: active,
            retired: retired,
            cleanupPending: cleanupPending,
          ),
        _ => const PushState(cleanupPending: true),
      };
    } on FormatException {
      return const PushState(cleanupPending: true);
    } on PlatformException {
      throw const MessagingUnavailable();
    }
  }

  Future<void> save(PushState state) async {
    try {
      await _preferences.setString(
        _key,
        jsonEncode({
          'pairing': state.pairing,
          'active': state.active,
          'retired': state.retired,
          'cleanupPending': state.cleanupPending,
        }),
      );
    } on PlatformException {
      throw const MessagingUnavailable();
    }
  }
}
