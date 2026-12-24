import 'package:apollo/live/domain/live_setup.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';

final class RpcLiveSetup implements LiveSetupSource {
  const new(this._client, {required this._canStartLive});

  /// Returns null while the phone isn't connected to Hermes.
  final ApolloRpcClient? Function() _client;
  final bool Function() _canStartLive;

  @override
  Future<LiveSetup> load() async {
    final client = _client();
    if (client == null) throw LiveSetupFailure.offline;
    if (!_canStartLive()) throw LiveSetupFailure.outdated;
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
