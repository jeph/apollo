import 'package:apollo/live/data/rpc_live_setup.dart';
import 'package:apollo/live/domain/live_setup.dart';
import 'package:apollo/rpc/domain/rpc_client_port.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeRpcClient extends Fake implements ApolloRpcClient {
  ApolloRpcException? failure;

  @override
  Future<LiveStatus> liveStatus() async {
    if (failure case final failure?) throw failure;
    return const LiveStatus(
      isSignedIn: false,
      voices: ['juniper', 'sol'],
      defaultVoice: 'juniper',
    );
  }
}

void main() {
  group('Asking Hermes about Live', () {
    late _FakeRpcClient client;

    setUp(() => client = _FakeRpcClient());

    test('should pass on the sign-in and the voices', () async {
      final (:isSignedIn, :voices, :defaultVoice) = await RpcLiveSetup(
        () => client,
        canStartLive: () => true,
      ).load();

      expect(isSignedIn, isFalse);
      expect(voices, ['juniper', 'sol']);
      expect(defaultVoice, 'juniper');
    });

    test('should say that the phone is not connected', () async {
      final setup = RpcLiveSetup(() => null, canStartLive: () => false);

      await expectLater(setup.load(), throwsA(LiveSetupFailure.offline));
    });

    test('should say that Hermes is too old for Live', () async {
      final setup = RpcLiveSetup(() => client, canStartLive: () => false);

      await expectLater(setup.load(), throwsA(LiveSetupFailure.outdated));
    });

    test('should say that Hermes did not answer', () async {
      client.failure = const RpcTransportException('Gone');
      final setup = RpcLiveSetup(() => client, canStartLive: () => true);

      await expectLater(setup.load(), throwsA(LiveSetupFailure.failed));
    });
  });
}
