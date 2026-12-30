import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/voice_call.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';

final class const RpcCallStarter(
  /// Returns null while the device isn't connected to Hermes.
  final ApolloRpcClient? Function() _client, {
  required final String Function() _language,
  required final Future<String?> Function() _timeZone,
  required final String Function() _agentName,

  /// The chat that the call goes on in.
  required final String? _conversationId,
}) implements CallStarter {
  @override
  Future<String> answer(String offer, {String? voice}) async {
    final client = _client();
    if (client == null) throw const CallUnavailable();
    try {
      return await client.startLive(
        offerSdp: offer,
        voice: voice,
        language: _language(),
        timeZone: await _timeZone(),
        agentName: _agentName(),
        conversationId: _conversationId,
      );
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
