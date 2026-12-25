import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/domain/pairing_code.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:meta/meta.dart';

@immutable
final class ProtocolMismatch {
  const new({
    required this.appProtocolVersion,
    required this.pluginProtocolVersion,
  });

  final int appProtocolVersion;
  final int pluginProtocolVersion;

  bool get pluginIsNewer => pluginProtocolVersion > appProtocolVersion;
}

sealed class GatewaySessionCheck {
  const new();
}

final class GatewayConnected extends GatewaySessionCheck {
  const new();
}

final class GatewayRevoked extends GatewaySessionCheck {
  const new();
}

final class GatewayVersionMismatch extends GatewaySessionCheck {
  const new(this.mismatch);

  final ProtocolMismatch mismatch;
}

final class GatewayUnreachable extends GatewaySessionCheck {
  const new();
}

final class CredentialStorageException implements Exception {
  const new();
}

abstract interface class GatewayCredentialRepository {
  Future<PairedGateway?> load();

  Future<void> save(PairedGateway gateway);

  Future<void> clear();
}

abstract interface class PairingGatewayConnector {
  Future<PairCredentials> pair({
    required PairingCode code,
    required String deviceName,
  });

  Future<GatewaySessionCheck> verifyPairedGateway(PairedGateway gateway);
}

abstract interface class DeviceNameProvider {
  String resolveDeviceName();
}
