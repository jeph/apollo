import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/voice_call.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';

final class RpcCallStarter implements CallStarter {
  const new(
    this._client, {
    required this._language,
    required this._timeZone,
    required this._agentName,
  });

  /// Returns null while the phone isn't connected to Hermes.
  final ApolloRpcClient? Function() _client;
  final String Function() _language;
  final Future<String?> Function() _timeZone;

  /// Returns null for the default name. Plugins from before agents had names
  /// refuse requests with one.
  final String? Function() _agentName;

  @override
  Future<String> answer(
    String offer, {
    required String conversationId,
    String? voice,
  }) async {
    final client = _client();
    if (client == null) throw const CallUnavailable();
    try {
      final call = await client.startLive(
        conversationId: conversationId,
        offerSdp: offer,
        voice: voice,
        language: _language(),
        timeZone: await _timeZone(),
        agentName: _agentName(),
      );
      return call.answerSdp;
    } on ApolloRpcException catch (error) {
      throw switch (error) {
        LiveNotSignedInRpcException() => const NotSignedIn(),
        LiveUsedUpRpcException(:final resetsAt) => UsedUp(resetsAt: resetsAt),
        LiveRefusedRpcException(:final providerMessage) => CallRefused(
          providerMessage: providerMessage,
        ),
        _ => const CallUnavailable(),
      };
    }
  }
}
