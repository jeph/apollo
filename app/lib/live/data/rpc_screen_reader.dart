import 'dart:typed_data';

import 'package:apollo/live/domain/screen_reader.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';

final class RpcScreenReader implements ScreenReader {
  const new(this._client, {required this._agentName});

  /// Returns null while the phone isn't connected to Hermes.
  final ApolloRpcClient? Function() _client;

  /// Returns null for the default name.
  final String? Function() _agentName;

  @override
  Future<String?> describe(Uint8List jpeg) => _look(jpeg);

  @override
  Future<String?> answer(String question, Uint8List jpeg) =>
      _look(jpeg, question: question);

  Future<String?> _look(Uint8List jpeg, {String? question}) async {
    final client = _client();
    if (client == null) throw const LookFailure(LookProblem.unavailable);
    try {
      return await client.lookAtScreen(
        jpeg,
        question: question,
        agentName: _agentName(),
      );
    } on ApolloRpcException catch (error) {
      throw LookFailure(switch (error) {
        LiveNotSignedInRpcException() => LookProblem.notSignedIn,
        LiveUsedUpRpcException() => LookProblem.usedUp,
        UnknownMethodRpcException() => LookProblem.pluginTooOld,
        LiveTooSlowRpcException() => LookProblem.tooSlow,
        _ => LookProblem.unavailable,
      });
    }
  }
}
