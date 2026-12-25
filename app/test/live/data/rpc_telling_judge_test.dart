import 'package:apollo/live/data/rpc_telling_judge.dart';
import 'package:apollo/live/domain/telling_judge.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeRpcClient extends Fake implements ApolloRpcClient {
  ApolloRpcException? refusal;

  @override
  Future<bool> checkTelling(
    String text, {
    required bool isSummary,
    required List<SaidLine> said,
  }) async {
    if (refusal case final refusal?) throw refusal;
    return text == 'At 8:15.' && !isSummary && said.length == 1;
  }
}

void main() {
  group('Judging a telling through Hermes', () {
    late _FakeRpcClient client;

    setUp(() => client = _FakeRpcClient());

    Future<bool?> ask(ApolloRpcClient? client) => RpcTellingJudge(() => client)
        .wasTold(
          'At 8:15.',
          isSummary: false,
          said: const [(isUser: false, text: 'At eight', isCutOff: true)],
        );

    test('should return the verdict', () async {
      expect(await ask(client), isTrue);
    });

    test('should not decide without a connection to Hermes', () async {
      expect(await ask(null), isNull);
    });

    for (final refusal in const <ApolloRpcException>[
      UnknownMethodRpcException('An older plugin'),
      LiveRefusedRpcException('Too many'),
      LiveTooSlowRpcException('Slow'),
      LiveNotSignedInRpcException('No'),
      RpcTransportException('Gone'),
    ]) {
      test('should not decide after ${refusal.runtimeType}', () async {
        client.refusal = refusal;

        expect(await ask(client), isNull);
      });
    }
  });
}
