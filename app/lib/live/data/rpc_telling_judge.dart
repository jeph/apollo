import 'package:apollo/live/domain/telling_judge.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';

final class RpcTellingJudge implements TellingJudge {
  const new(this._client);

  /// Returns null while the phone isn't connected to Hermes.
  final ApolloRpcClient? Function() _client;

  @override
  Future<bool?> wasTold(
    String text, {
    required bool isSummary,
    required List<SaidLine> said,
  }) async {
    try {
      return await _client()?.checkTelling(
        text,
        isSummary: isSummary,
        said: said,
      );
    } on ApolloRpcException {
      return null;
    }
  }
}
