import 'dart:typed_data';

import 'package:apollo/noise/domain/noise_exceptions.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/pairing/domain/pairing_service.dart';
import 'package:apollo/rpc/domain/rpc_constants.dart';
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

    test(
      'should return PairingCodeExpired when Hermes refuses the code',
      () async {
        final repo = MemoryGatewayCredentialRepository();
        final service = buildTestPairingService(
          repository: repo,
          connector: StubPairingGatewayConnector(
            onPair: (_, _) =>
                Future.error(const UnauthorizedRpcException('refused')),
          ),
        );
        final rawCode = await buildValidPairingCodeUri();

        final result = await service.pairWithCode(rawCode);

        expect(result, isA<PairingCodeExpired>());
        expect(repo.stored, isNull);
      },
    );

    test(
      'should return PairingCodeExpired when plugin says pairing unavailable',
      () async {
        final repo = MemoryGatewayCredentialRepository();
        final service = buildTestPairingService(
          repository: repo,
          connector: StubPairingGatewayConnector(
            onPair: (_, _) => Future.error(
              const PairingUnavailableException('already burned'),
            ),
          ),
        );
        final rawCode = await buildValidPairingCodeUri();

        final result = await service.pairWithCode(rawCode);

        expect(result, isA<PairingCodeExpired>());
        expect(repo.stored, isNull);
      },
    );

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
                minProtocolVersion: 3,
                maxProtocolVersion: 4,
              ),
            ),
          ),
        );
        final rawCode = await buildValidPairingCodeUri();

        final result = await service.pairWithCode(rawCode);

        expect(result, isA<PairingVersionMismatch>());
        final mismatch = (result as PairingVersionMismatch).mismatch;
        expect(mismatch.appProtocolVersion, apolloProtocolVersion);
        expect(mismatch.pluginMinProtocolVersion, equals(3));
        expect(mismatch.pluginMaxProtocolVersion, equals(4));
        expect(repo.stored, isNull);
      },
    );

    test(
      'should not blame the code when the handshake is interrupted',
      () async {
        final service = buildTestPairingService(
          connector: StubPairingGatewayConnector(
            onPair: (_, _) => Future.error(
              const NoiseHandshakeFailedException('connection dropped'),
            ),
          ),
        );

        final result = await service.pairWithCode(
          await buildValidPairingCodeUri(),
        );

        expect(result, isA<PairingConnectionFailed>());
      },
    );

    test(
      'should return PairingConnectionFailed when relay transport fails',
      () async {
        final service = buildTestPairingService(
          connector: StubPairingGatewayConnector(
            onPair: (_, _) =>
                Future.error(const RpcTransportException('connection refused')),
          ),
        );
        final rawCode = await buildValidPairingCodeUri();

        final result = await service.pairWithCode(rawCode);

        expect(result, isA<PairingConnectionFailed>());
      },
    );

    test(
      'should reject malformed credential key lengths without saving',
      () async {
        final repo = MemoryGatewayCredentialRepository();
        final service = buildTestPairingService(
          repository: repo,
          connector: StubPairingGatewayConnector(
            onPair: (_, _) async => const PairHandshakeResult(
              helloInfo: HelloInfo(
                protocolVersion: 1,
                pluginVersion: '0.1.0',
                minProtocolVersion: 1,
                maxProtocolVersion: 1,
              ),
              credentials: PairCredentials(
                deviceId: 'dev-bad',
                deviceSecret: 'AAAA',
                previewKey: 'BBBB',
              ),
            ),
          ),
        );
        final rawCode = await buildValidPairingCodeUri();

        final result = await service.pairWithCode(rawCode);

        expect(result, isA<PairingConnectionFailed>());
        expect(repo.stored, isNull);
      },
    );

    test('should clear stored credentials when unpair is called', () async {
      final repo = MemoryGatewayCredentialRepository(buildTestPairedGateway());
      final service = buildTestPairingService(repository: repo);

      await service.unpair();

      expect(repo.stored, isNull);
      expect(repo.clearCalls, equals(1));
    });
  });

  group('PairedGateway', () {
    test('should reject short keys in PairedGateway constructor', () {
      expect(
        () => PairedGateway(
          relayUri: Uri.parse('wss://relay.example.com'),
          mailboxId: 'mb-1',
          pluginPublicKey: Uint8List(31),
          deviceId: 'dev-1',
          deviceSecret: Uint8List(32),
          previewKey: Uint8List(32),
          gatewayFingerprint: '3F9AC21B77E04D18',
          deviceName: 'iPhone',
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });
}
