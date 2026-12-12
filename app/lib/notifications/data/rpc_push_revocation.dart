import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/rpc/domain/gateway_connection_service.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';

final class RpcPushRevocation {
  const new({required this._connectionService});

  final GatewayConnectionService _connectionService;

  Future<void> unregister(PairedGateway gateway) async {
    try {
      await _clearToken(gateway);
    } on UnauthorizedRpcException catch (error) {
      throw ChatUnauthorizedException(error.message);
    } on RpcTransportException catch (error) {
      throw ChatGatewayUnavailableException(
        'Could not connect to the gateway to clear the push token',
        reason: isHermesUnavailableRelayCloseCode(error.errorCode)
            ? ChatUnreachableReason.hermes
            : ChatUnreachableReason.relay,
      );
    } on ApolloRpcException catch (error) {
      throw ChatGatewayUnavailableException(error.message);
    } on NoiseSessionException {
      throw const ChatGatewayUnavailableException(
        'Could not establish a secure session to clear the push token',
      );
    }
  }

  Future<void> _clearToken(PairedGateway gateway) async {
    final connected = await _connectionService.connectAndNegotiate(
      target: gateway.toConnectionTarget(),
      psk: gateway.deviceSecret,
      remoteStaticPublicKey: gateway.pluginPublicKey,
    );
    try {
      await connected.client.setPushToken(token: null);
    } finally {
      await connected.close();
    }
  }
}
