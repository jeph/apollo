import 'package:apollo/live/domain/live_setup.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';

final class RpcLiveSetup implements LiveSetupSource {
  const new(this._client);

  /// Returns null while the phone isn't connected to Hermes.
  final ApolloRpcClient? Function() _client;

  @override
  Future<LiveSetup> load() async {
    final client = _client();
    if (client == null) throw LiveSetupFailure.offline;
    try {
      final LiveStatus(:isSignedIn, :voices, :defaultVoice) = await client
          .liveStatus();
      return (
        isSignedIn: isSignedIn,
        voices: voices,
        defaultVoice: defaultVoice,
      );
    } on ApolloRpcException {
      throw LiveSetupFailure.failed;
    }
  }
}
