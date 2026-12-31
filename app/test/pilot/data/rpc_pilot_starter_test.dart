import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/pilot/data/rpc_pilot_starter.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeRpcClient extends Fake implements ApolloRpcClient {
  Map<String, Object?>? request;
  ApolloRpcException? refusal;

  @override
  Future<String> startPilot({
    required String offerSdp,
    required int width,
    required int height,
    required String language,
    required String agentName,
    String? timeZone,
  }) async {
    request = {
      'offer': offerSdp,
      'width': width,
      'height': height,
      'language': language,
      'time zone': timeZone,
      'agent name': agentName,
    };
    if (refusal case final refusal?) throw refusal;
    return 'the answer';
  }
}

void main() {
  group('Starting Pilot through Hermes', () {
    final client = _FakeRpcClient();
    setUp(() => client.refusal = null);

    Future<String> start({required ApolloRpcClient? client}) => RpcPilotStarter(
      () => client,
      language: () => 'pt-PT',
      timeZone: () async => 'Europe/Lisbon',
      agentName: () => 'Jarvis',
    ).answer((sdp: 'the offer', width: 720, height: 1600));

    test('should return the answer of OpenAI', () async {
      expect(await start(client: client), 'the answer');
      expect(client.request, {
        'offer': 'the offer',
        'width': 720,
        'height': 1600,
        'language': 'pt-PT',
        'time zone': 'Europe/Lisbon',
        'agent name': 'Jarvis',
      });
    });

    test('should be unavailable without a connection to Hermes', () async {
      await expectLater(start(client: null), throwsA(const CallUnavailable()));
    });

    test('should say why Hermes could not start it', () async {
      client.refusal = const LiveNotSignedInRpcException('No sign-in');

      await expectLater(start(client: client), throwsA(const NotSignedIn()));
    });
  });
}
