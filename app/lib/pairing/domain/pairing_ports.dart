import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/domain/pairing_code.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:meta/meta.dart';

@immutable
final class ProtocolMismatch {
  const new({
    required this.appProtocolVersion,
    required this.pluginMinProtocolVersion,
    required this.pluginMaxProtocolVersion,
  });

  new unsupported(
    UnsupportedProtocolVersionException error, {
    required this.appProtocolVersion,
  }) : pluginMinProtocolVersion = error.minProtocolVersion,
       pluginMaxProtocolVersion = error.maxProtocolVersion;

  final int appProtocolVersion;
  final int? pluginMinProtocolVersion;
  final int? pluginMaxProtocolVersion;

  bool get pluginIsNewer =>
      pluginMinProtocolVersion == null ||
      pluginMinProtocolVersion! > appProtocolVersion;

  String get pluginProtocolLabel {
    final minV = pluginMinProtocolVersion;
    final maxV = pluginMaxProtocolVersion;
    if (minV != null && maxV != null && minV != maxV) {
      return 'protocol $minV–$maxV';
    }
    final single = minV ?? maxV;
    return single != null ? 'protocol $single' : 'incompatible';
  }
}

@immutable
final class PairHandshakeResult {
  const new({required this.helloInfo, required this.credentials});

  final HelloInfo helloInfo;
  final PairCredentials credentials;
}

sealed class GatewaySessionCheck {
  const new();
}

final class GatewayConnected extends GatewaySessionCheck {
  const new(this.helloInfo);

  final HelloInfo helloInfo;
}

final class GatewayRevoked extends GatewaySessionCheck {
  const new();
}

final class GatewayVersionMismatch extends GatewaySessionCheck {
  const new(this.mismatch);

  final ProtocolMismatch mismatch;
}

final class GatewayUnreachable extends GatewaySessionCheck {
  const new(this.message);

  final String message;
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
  Future<PairHandshakeResult> pair({
    required PairingCode code,
    required String deviceName,
  });

  Future<GatewaySessionCheck> verifyPairedGateway(PairedGateway gateway);
}

abstract interface class DeviceNameProvider {
  String resolveDeviceName();
}
