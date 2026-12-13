import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/domain/pairing_code.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/rpc/domain/gateway_connection_service.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';

final class RpcPairingGatewayConnector implements PairingGatewayConnector {
  const new({
    required this._connectionService,
    this._protocolVersion = apolloProtocolVersion,
  });

  final GatewayConnectionService _connectionService;
  final int _protocolVersion;

  @override
  Future<PairHandshakeResult> pair({
    required PairingCode code,
    required String deviceName,
  }) async {
    final target = RelayConnectionTarget.pairing(
      relayUri: code.relayUri,
      mailboxId: code.mailboxId,
      challengeId: code.challengeId,
    );
    final connected = await _connectionService.connectAndNegotiate(
      target: target,
      psk: code.pairingSecret,
      remoteStaticPublicKey: code.pluginPublicKey,
      protocolVersion: _protocolVersion,
    );
    try {
      final credentials = await connected.client.pair(deviceName: deviceName);
      return PairHandshakeResult(
        helloInfo: connected.helloInfo,
        credentials: credentials,
      );
    } finally {
      await connected.close();
    }
  }

  @override
  Future<GatewaySessionCheck> verifyPairedGateway(PairedGateway gateway) async {
    try {
      return await _connectAndCheck(gateway);
    } on UnsupportedProtocolVersionException catch (error) {
      return GatewayVersionMismatch(
        ProtocolMismatch(
          appProtocolVersion: _protocolVersion,
          pluginMinProtocolVersion: error.minProtocolVersion,
          pluginMaxProtocolVersion: error.maxProtocolVersion,
        ),
      );
    } on NoiseHandshakeFailedException {
      return const GatewayRevoked();
    } on NoiseAuthenticationException {
      return const GatewayRevoked();
    } on RpcTransportException catch (error) {
      return GatewayUnreachable(error.message);
    } on ApolloRpcException catch (error) {
      return GatewayUnreachable(error.message);
    }
  }

  Future<GatewayConnected> _connectAndCheck(PairedGateway gateway) async {
    final connected = await _connectionService.connectAndNegotiate(
      target: gateway.toConnectionTarget(),
      psk: gateway.deviceSecret,
      remoteStaticPublicKey: gateway.pluginPublicKey,
      protocolVersion: _protocolVersion,
    );
    try {
      return GatewayConnected(connected.helloInfo);
    } finally {
      await connected.close();
    }
  }
}
