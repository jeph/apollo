import 'package:apollo/live/data/rpc_call_failure.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/pilot/domain/pilot_phone.dart';
import 'package:apollo/pilot/domain/pilot_starter.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';

final class const RpcPilotStarter(
  /// Returns null while the device isn't connected to Hermes.
  final ApolloRpcClient? Function() _client, {
  required final String Function() _language,
  required final Future<String?> Function() _timeZone,
  required final String Function() _agentName,
  required final String _conversationId,
}) implements PilotStarter {
  @override
  Future<String> answer(PilotOffer offer) async {
    final client = _client();
    if (client == null) throw const CallUnavailable();
    try {
      return await _startInChat(client, offer);
    } on ApolloRpcException catch (error) {
      throw callFailureOf(error);
    }
  }

  Future<String> _startInChat(ApolloRpcClient client, PilotOffer offer) async {
    try {
      return await _start(client, offer, conversationId: _conversationId);
    } on InvalidRpcParamsException {
      // Older plugins refuse the chat. Pilot also works without it.
      return await _start(client, offer);
    }
  }

  Future<String> _start(
    ApolloRpcClient client,
    PilotOffer offer, {
    String? conversationId,
  }) async => await client.startPilot(
    offerSdp: offer.sdp,
    width: offer.width,
    height: offer.height,
    language: _language(),
    timeZone: await _timeZone(),
    agentName: _agentName(),
    conversationId: conversationId,
  );
}
