import 'package:apollo/noise/domain/binary_transport_channel.dart';
import 'package:apollo/noise/domain/noise_session.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';

abstract interface class ApolloRpcClient {
  Future<HelloInfo> hello({int protocolVersion = apolloProtocolVersion});

  Future<PairCredentials> pair({required String deviceName});

  Stream<RpcServerEvent> get events;

  Future<void> close();
}

abstract interface class ApolloRpcClientFactory {
  ApolloRpcClient create(NoiseEncryptedChannel channel);
}

abstract interface class WebSocketTransportConnector {
  Future<BinaryTransportChannel> connect(Uri uri);
}
