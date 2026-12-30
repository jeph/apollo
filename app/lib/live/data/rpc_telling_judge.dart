import 'package:apollo/live/domain/telling_judge.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';

final class const RpcTellingJudge(
  /// Returns null while the device isn't connected to Hermes.
  final ApolloRpcClient? Function() _client,
) implements TellingJudge {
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
