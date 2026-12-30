import 'package:apollo/pairing/domain/pairing_service.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/pairing_fakes.dart';

void main() {
  group('PairingService', () {
    test('should pair with valid code and persist credentials', () async {
      final repo = MemoryGatewayCredentialRepository();
      String? sentDeviceName;
      final connector = StubPairingGatewayConnector(
        onPair: (code, deviceName) {
          sentDeviceName = deviceName;
          return StubPairingGatewayConnector().pair(
            code: code,
            deviceName: deviceName,
          );
        },
      );
      final service = buildTestPairingService(
        repository: repo,
        connector: connector,
      );
      final rawCode = await buildValidPairingCodeUri(
        relayPassword: 'open sesame',
      );

      final result = await service.pairWithCode(rawCode);

      expect(result, isA<PairingSucceeded>());
      final gateway = (result as PairingSucceeded).gateway;
      expect(sentDeviceName, equals('Test iPhone'));
      expect(gateway.relayPassword, 'open sesame');
      expect(gateway.toConnectionTarget().relayPassword, 'open sesame');
      expect(gateway.deviceId, equals('dev-test-1'));
      expect(gateway.deviceSecret.length, equals(32));
      expect(gateway.previewKey.length, equals(32));
      expect(gateway.gatewayFingerprint.length, equals(16));
      expect(repo.stored, equals(gateway));
    });

    for (final (reason, refusal) in const [
      ('Hermes refuses the code', UnauthorizedRpcException('refused')),
      (
        'plugin says pairing unavailable',
        PairingUnavailableException('already burned'),
      ),
    ]) {
      test('should return PairingCodeExpired when $reason', () async {
        final repo = MemoryGatewayCredentialRepository();
        final service = buildTestPairingService(
          repository: repo,
          connector: StubPairingGatewayConnector(
            onPair: (_, _) => Future.error(refusal),
          ),
        );
        final rawCode = await buildValidPairingCodeUri();

        final result = await service.pairWithCode(rawCode);

        expect(result, isA<PairingCodeExpired>());
        expect(repo.stored, isNull);
      });
    }

    test(
      'should return PairingVersionMismatch when hello rejects version',
      () async {
        final repo = MemoryGatewayCredentialRepository();
        final service = buildTestPairingService(
          repository: repo,
          connector: StubPairingGatewayConnector(
            onPair: (_, _) => Future.error(
              const UnsupportedProtocolVersionException(
                'protocol too old',
                protocolVersion: 3,
              ),
            ),
          ),
        );
        final rawCode = await buildValidPairingCodeUri();

        final result = await service.pairWithCode(rawCode);

        expect(result, isA<PairingVersionMismatch>());
        final mismatch = (result as PairingVersionMismatch).mismatch;
        expect(mismatch.pluginProtocolVersion, equals(3));
        expect(repo.stored, isNull);
      },
    );

    for (final (problem, failure) in const [
      (
        'the handshake is interrupted',
        GatewayUnavailableRpcException('connection dropped'),
      ),
      ('relay transport fails', RpcTransportException('connection refused')),
    ]) {
      test('should not blame the code when $problem', () async {
        final service = buildTestPairingService(
          connector: StubPairingGatewayConnector(
            onPair: (_, _) => Future.error(failure),
          ),
        );
        final rawCode = await buildValidPairingCodeUri();

        final result = await service.pairWithCode(rawCode);

        expect(result, isA<PairingConnectionFailed>());
      });
    }

    test(
      'should reject malformed credential key lengths without saving',
      () async {
        final repo = MemoryGatewayCredentialRepository();
        final service = buildTestPairingService(
          repository: repo,
          connector: StubPairingGatewayConnector(
            onPair: (_, _) async => const PairCredentials(
              deviceId: 'dev-bad',
              deviceSecret: 'AAAA',
              previewKey: 'BBBB',
            ),
          ),
        );
        final rawCode = await buildValidPairingCodeUri();

        final result = await service.pairWithCode(rawCode);

        expect(result, isA<PairingConnectionFailed>());
        expect(repo.stored, isNull);
      },
    );

    test('should not use up the code when Android keeps the relay out of reach '
        'and the user leaves it at that', () async {
      final localNetwork = FakeLocalNetwork(isAllowed: false);
      final service = buildTestPairingService(
        connector: StubPairingGatewayConnector(
          onPair: (_, _) => fail('The code works only once'),
        ),
        localNetwork: localNetwork,
      );
      final rawCode = await buildValidPairingCodeUri(
        relayUrl: 'ws://192.168.1.9:8080',
      );

      final result = await service.pairWithCode(rawCode);

      expect(result, isA<PairingLocalNetworkBlocked>());
      expect(localNetwork.requestedHosts, ['192.168.1.9']);
    });

    test('should clear stored credentials when unpair is called', () async {
      final repo = MemoryGatewayCredentialRepository(buildTestPairedGateway());
      final service = buildTestPairingService(repository: repo);

      await service.unpair();

      expect(repo.stored, isNull);
      expect(repo.clearCalls, equals(1));
    });
  });
}
