import 'package:apollo/rpc/data/wire_mappers.dart';
import 'package:apollo/rpc/data/wire_types.g.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RelayConnectionTarget', () {
    test('should build wss app URI from https base URL with device_id', () {
      final target = RelayConnectionTarget(
        relayUri: Uri.parse('https://relay.example.com/apollo/'),
        mailboxId: 'mbx-123',
        deviceId: 'dev-456',
      );

      expect(
        target.toWebSocketUri(),
        equals(
          Uri.parse(
            'wss://relay.example.com/apollo/v1/app/mbx-123?device_id=dev-456',
          ),
        ),
      );
    });

    test('should build ws app URI from http base URL without device_id', () {
      final target = RelayConnectionTarget(
        relayUri: Uri.parse('http://127.0.0.1:8080'),
        mailboxId: 'mbx-local',
      );

      expect(
        target.toWebSocketUri(),
        equals(Uri.parse('ws://127.0.0.1:8080/v1/app/mbx-local')),
      );
    });

    test('should reject blank mailboxId', () {
      expect(
        () => RelayConnectionTarget(
          relayUri: Uri.parse('ws://127.0.0.1:8080'),
          mailboxId: '   ',
        ),
        throwsArgumentError,
      );
    });

    test('should reject blank deviceId when supplied', () {
      expect(
        () => RelayConnectionTarget(
          relayUri: Uri.parse('ws://127.0.0.1:8080'),
          mailboxId: 'mbx-1',
          deviceId: '  ',
        ),
        throwsArgumentError,
      );
    });

    test('should reject unsupported relay URI scheme', () {
      final target = RelayConnectionTarget(
        relayUri: Uri.parse('ftp://relay.example.com'),
        mailboxId: 'mbx-1',
      );

      expect(target.toWebSocketUri, throwsArgumentError);
    });
  });

  group('Wire mappers', () {
    test('should map HelloResult wire DTO to HelloInfo domain model', () {
      final wire = HelloResult(
        protocolVersion: 1,
        pluginVersion: '0.1.0',
        minProtocolVersion: 1,
        maxProtocolVersion: 2,
      );

      expect(
        helloInfoFromWire(wire),
        equals(
          const HelloInfo(
            protocolVersion: 1,
            pluginVersion: '0.1.0',
            minProtocolVersion: 1,
            maxProtocolVersion: 2,
          ),
        ),
      );
    });

    test('should map PairResult wire DTO to PairCredentials domain model', () {
      final wire = PairResult(
        deviceId: 'dev-1',
        deviceSecret: 'sec-b64',
        previewKey: 'prev-b64',
      );

      expect(
        pairCredentialsFromWire(wire),
        equals(
          const PairCredentials(
            deviceId: 'dev-1',
            deviceSecret: 'sec-b64',
            previewKey: 'prev-b64',
          ),
        ),
      );
    });

    test(
      'should map unsupported_protocol_version error data with version range',
      () {
        final mapped = mapRpcErrorToDomain(
          code: -32001,
          message: 'Unsupported protocol version',
          data: {
            'reason': 'unsupported_protocol_version',
            'details': 'version 99 unsupported',
            'min_protocol_version': 1,
            'max_protocol_version': 2,
          },
        );

        expect(mapped, isA<UnsupportedProtocolVersionException>());
        final versionError = mapped as UnsupportedProtocolVersionException;
        expect(versionError.message, equals('version 99 unsupported'));
        expect(versionError.minProtocolVersion, equals(1));
        expect(versionError.maxProtocolVersion, equals(2));
      },
    );

    test('should map pairing_unavailable error data to domain exception', () {
      final mapped = mapRpcErrorToDomain(
        code: -32002,
        message: 'Pairing unavailable',
        data: {
          'reason': 'pairing_unavailable',
          'details': 'not active',
          'min_protocol_version': null,
          'max_protocol_version': null,
        },
      );

      expect(mapped, isA<PairingUnavailableException>());
      expect(mapped.message, equals('not active'));
    });

    test('should map invalid params code without structured data', () {
      final mapped = mapRpcErrorToDomain(
        code: -32602,
        message: 'Invalid params',
        data: 'raw string',
      );

      expect(mapped, isA<InvalidRpcParamsException>());
    });

    test('should fall back to RpcTransportException for unknown reasons', () {
      final mapped = mapRpcErrorToDomain(
        code: -32099,
        message: 'Server error',
        data: {
          'reason': 'future_error_kind',
          'details': 'something new',
          'min_protocol_version': null,
          'max_protocol_version': null,
        },
      );

      expect(mapped, isA<RpcTransportException>());
      final transportError = mapped as RpcTransportException;
      expect(transportError.errorCode, equals(-32099));
      expect(transportError.message, equals('something new'));
    });
  });
}
