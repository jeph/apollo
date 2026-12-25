import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/domain/pairing_code.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/rpc/domain/gateway_connection_service.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';

final class RpcPairingGatewayConnector implements PairingGatewayConnector {
  const new({required this._connectionService});

  final GatewayConnectionService _connectionService;

  @override
  Future<PairCredentials> pair({
    required PairingCode code,
    required String deviceName,
  }) async {
    final target = RelayConnectionTarget.pairing(
      relayUri: code.relayUri,
      mailboxId: code.mailboxId,
      challengeId: code.challengeId,
      relayPassword: code.relayPassword,
    );
    final connected = await _connectionService.connectAndNegotiate(
      target: target,
      psk: code.pairingSecret,
      remoteStaticPublicKey: code.pluginPublicKey,
    );
    try {
      return await connected.client.pair(deviceName: deviceName);
    } finally {
      await connected.close();
    }
  }

  @override
  Future<GatewaySessionCheck> verifyPairedGateway(PairedGateway gateway) async {
    try {
      final connected = await _connectionService.connectAndNegotiate(
        target: gateway.toConnectionTarget(),
        psk: gateway.deviceSecret,
        remoteStaticPublicKey: gateway.pluginPublicKey,
      );
      await connected.close();
      return const GatewayConnected();
    } on UnsupportedProtocolVersionException catch (error) {
      return GatewayVersionMismatch(
        ProtocolMismatch(
          appProtocolVersion: apolloProtocolVersion,
          pluginProtocolVersion: error.protocolVersion,
        ),
      );
    } on UnauthorizedRpcException {
      return const GatewayRevoked();
    } on NoiseSessionException {
      return const GatewayUnreachable();
    } on ApolloRpcException {
      return const GatewayUnreachable();
    }
  }
}
