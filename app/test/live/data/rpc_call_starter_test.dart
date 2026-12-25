import 'package:apollo/live/data/rpc_call_starter.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeRpcClient extends Fake implements ApolloRpcClient {
  Map<String, String?>? request;
  ApolloRpcException? refusal;

  @override
  Future<StartedLiveCall> startLive({
    required String conversationId,
    required String offerSdp,
    String? voice,
    String? language,
    String? timeZone,
    String? agentName,
  }) async {
    request = {
      'conversation': conversationId,
      'offer': offerSdp,
      'voice': voice,
      'language': language,
      'time zone': timeZone,
      'agent name': agentName,
    };
    if (refusal case final refusal?) throw refusal;
    return const StartedLiveCall(callId: 'call', answerSdp: 'the answer');
  }
}

void main() {
  group('Starting a call through Hermes', () {
    late _FakeRpcClient client;

    setUp(() => client = _FakeRpcClient());

    RpcCallStarter starter({ApolloRpcClient? client}) => RpcCallStarter(
      () => client,
      language: () => 'pt-PT',
      timeZone: () async => 'Europe/Lisbon',
      agentName: () => 'Jarvis',
    );

    Future<String> start() =>
        starter(client: client)
            .answer('the offer', conversationId: 'chat', voice: 'juniper');

    test('should return the answer of OpenAI', () async {
      expect(await start(), 'the answer');
      expect(client.request, {
        'conversation': 'chat',
        'offer': 'the offer',
        'voice': 'juniper',
        'language': 'pt-PT',
        'time zone': 'Europe/Lisbon',
        'agent name': 'Jarvis',
      });
    });

    test('should be unavailable without a connection to Hermes', () async {
      await expectLater(
        starter().answer('the offer', conversationId: 'chat'),
        throwsA(const CallUnavailable()),
      );
    });

    final resetsAt = DateTime.utc(2026, 12, 25, 8);
    for (final (refusal, failure) in <(ApolloRpcException, CallFailure)>[
      (const LiveNotSignedInRpcException('No sign-in'), const NotSignedIn()),
      (
        LiveUsedUpRpcException('Used up', resetsAt: resetsAt),
        UsedUp(resetsAt: resetsAt),
      ),
      (
        const LiveRefusedRpcException('Refused', providerMessage: 'Not here'),
        const CallRefused(providerMessage: 'Not here'),
      ),
      (const LiveUnavailableRpcException('Down'), const CallUnavailable()),
      (const RpcTransportException('Gone'), const CallUnavailable()),
    ]) {
      test('should turn ${refusal.runtimeType} into '
          '${failure.runtimeType}', () async {
        client.refusal = refusal;

        await expectLater(start(), throwsA(failure));
      });
    }
  });
}
