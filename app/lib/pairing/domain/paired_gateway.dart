import 'dart:typed_data';

import 'package:apollo/pairing/domain/pairing_code.dart';
import 'package:apollo/pairing/domain/pairing_constants.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:meta/meta.dart';

@immutable
final class PairedGateway {
  new({
    required this.relayUri,
    required this.mailboxId,
    required this.pluginPublicKey,
    required this.deviceId,
    required this.deviceSecret,
    required this.previewKey,
    required this.gatewayFingerprint,
    required this.deviceName,
    this.relayPassword,
  }) {
    if (mailboxId.trim().isEmpty) {
      throw ArgumentError.value(mailboxId, 'mailboxId', 'must not be empty');
    }
    if (deviceId.trim().isEmpty) {
      throw ArgumentError.value(deviceId, 'deviceId', 'must not be empty');
    }
    if (pluginPublicKey.length != pairingKeyByteLength) {
      throw ArgumentError.value(
        pluginPublicKey.length,
        'pluginPublicKey',
        'must be $pairingKeyByteLength bytes',
      );
    }
    if (deviceSecret.length != pairingKeyByteLength) {
      throw ArgumentError.value(
        deviceSecret.length,
        'deviceSecret',
        'must be $pairingKeyByteLength bytes',
      );
    }
    if (previewKey.length != pairingKeyByteLength) {
      throw ArgumentError.value(
        previewKey.length,
        'previewKey',
        'must be $pairingKeyByteLength bytes',
      );
    }
  }

  final Uri relayUri;
  final String mailboxId;
  final Uint8List pluginPublicKey;
  final String deviceId;
  final Uint8List deviceSecret;
  final Uint8List previewKey;
  final String gatewayFingerprint;
  final String deviceName;
  final String? relayPassword;

  String get formattedFingerprint =>
      formatGatewayFingerprint(gatewayFingerprint);

  String get relayHostLabel {
    if (relayUri.hasPort) {
      return '${relayUri.host}:${relayUri.port}';
    }
    return relayUri.host;
  }

  RelayConnectionTarget toConnectionTarget() {
    return RelayConnectionTarget.device(
      relayUri: relayUri,
      mailboxId: mailboxId,
      deviceId: deviceId,
      relayPassword: relayPassword,
    );
  }
}
