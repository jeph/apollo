import 'dart:typed_data';

import 'package:apollo/pairing/domain/pairing_code.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:meta/meta.dart';

@immutable
final class PairedGateway({
  required final Uri relayUri,
  required final String mailboxId,
  required final Uint8List pluginPublicKey,
  required final String deviceId,
  required final Uint8List deviceSecret,
  required final Uint8List previewKey,
  required final String gatewayFingerprint,
  final String? relayPassword,
}) {
  this {
    if (deviceId.trim().isEmpty) {
      throw ArgumentError.value(deviceId, 'deviceId', 'must not be empty');
    }
  }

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
      psk: deviceSecret,
      pluginPublicKey: pluginPublicKey,
      deviceId: deviceId,
      relayPassword: relayPassword,
    );
  }
}
