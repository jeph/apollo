import 'dart:typed_data';

import 'package:apollo/live/data/rpc_screen_reader.dart';
import 'package:apollo/live/domain/screen_reader.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeRpcClient extends Fake implements ApolloRpcClient {
  final looks = <(Uint8List, String?, String?)>[];
  String? text;
  ApolloRpcException? refusal;

  @override
  Future<String?> lookAtScreen(
    Uint8List jpeg, {
    String? question,
    String? agentName,
  }) async {
    looks.add((jpeg, question, agentName));
    if (refusal case final refusal?) throw refusal;
    return text;
  }
}

void main() {
  group('Reading the screen through Hermes', () {
    final jpeg = Uint8List.fromList([1, 2, 3]);
    late _FakeRpcClient client;
    late RpcScreenReader reader;

    setUp(() {
      client = _FakeRpcClient();
      reader = RpcScreenReader(() => client, agentName: () => 'Jarvis');
    });

    test('should describe a picture and answer a question about it', () async {
      client.text = 'The balance is 12 euros.';

      expect(await reader.describe(jpeg), 'The balance is 12 euros.');
      expect(
        await reader.answer('What is my balance?', jpeg),
        'The balance is 12 euros.',
      );
      expect(client.looks, [
        (jpeg, null, 'Jarvis'),
        (jpeg, 'What is my balance?', 'Jarvis'),
      ]);
    });

    test('should be unavailable without a connection to Hermes', () async {
      await expectLater(
        RpcScreenReader(() => null, agentName: () => null).describe(jpeg),
        throwsA(const LookFailure(LookProblem.unavailable)),
      );
    });

    for (final (refusal, problem) in <(ApolloRpcException, LookProblem)>[
      (const LiveNotSignedInRpcException('No'), LookProblem.notSignedIn),
      (const LiveUsedUpRpcException('Used up'), LookProblem.usedUp),
      (const UnknownMethodRpcException('What?'), LookProblem.pluginTooOld),
      (const GatewayUnavailableRpcException('Off'), LookProblem.unavailable),
      (const LiveTooSlowRpcException('Slow'), LookProblem.tooSlow),
      (const LiveRefusedRpcException('Refused'), LookProblem.unavailable),
      (const LiveUnavailableRpcException('Down'), LookProblem.unavailable),
      (const RpcTransportException('Gone'), LookProblem.unavailable),
    ]) {
      test('should turn ${refusal.runtimeType} into ${problem.name}', () async {
        client.refusal = refusal;

        await expectLater(
          reader.answer('What is my balance?', jpeg),
          throwsA(LookFailure(problem)),
        );
      });
    }
  });
}
