import 'dart:convert';

import 'package:apollo/notifications/domain/push_installation.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

final class PushConsent {
  const new(this._preferences);

  static const _key = 'apollo.push_device';
  final SharedPreferencesAsync _preferences;

  Future<PushState> load() async {
    try {
      final value = await _preferences.getString(_key);
      if (value == null) return const PushState();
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
