import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/domain/pairing_code.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:meta/meta.dart';

@immutable
final class const ProtocolMismatch({required final int pluginProtocolVersion}) {
  bool get pluginIsNewer => pluginProtocolVersion > apolloProtocolVersion;
}

sealed class const GatewaySessionCheck();

final class const GatewayConnected() extends GatewaySessionCheck;

final class const GatewayRevoked() extends GatewaySessionCheck;

final class const GatewayVersionMismatch(final ProtocolMismatch mismatch)
    extends GatewaySessionCheck;

final class const GatewayUnreachable() extends GatewaySessionCheck;

final class const CredentialStorageException() implements Exception;

abstract interface class GatewayCredentialRepository() {
  Future<PairedGateway?> load();

  Future<void> save(PairedGateway gateway);

  Future<void> clear();
}

abstract interface class PairingGatewayConnector() {
  Future<PairCredentials> pair({
    required PairingCode code,
    required String deviceName,
  });

  Future<GatewaySessionCheck> verifyPairedGateway(PairedGateway gateway);
}

abstract interface class DeviceNameProvider() {
  String resolveDeviceName();
}
