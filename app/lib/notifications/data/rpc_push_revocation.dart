import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/rpc/domain/gateway_connection_service.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';

final class const RpcPushRevocation({
  required final GatewayConnectionService _connectionService,
}) {
  Future<void> unregister(PairedGateway gateway) async {
    try {
      await _clearGrant(gateway);
    } on ApolloRpcException {
      throw const ChatGatewayUnavailableException(
        'Could not clear push authorization',
      );
    }
  }

  Future<void> _clearGrant(PairedGateway gateway) async {
    final connected = await _connectionService.connectAndNegotiate(
      target: gateway.toConnectionTarget(),
    );
    try {
      await connected.clearPush();
    } finally {
      await connected.close();
    }
  }
}
