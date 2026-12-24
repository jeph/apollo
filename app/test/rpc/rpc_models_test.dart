import 'package:apollo/rpc/data/wire_mappers.dart';
import 'package:apollo/rpc/data/wire_types.g.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';
import 'package:apollo/rpc/domain/rpc_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RelayConnectionTarget', () {
    test('should build wss app URI from https base URL with device_id', () {
      final target = RelayConnectionTarget.device(
        relayUri: Uri.parse('https://relay.example.com/apollo/'),
        mailboxId: 'mbx-123',
        deviceId: 'dev-456',
      );

      expect(
        target.toWebSocketUri(),
        equals(
          Uri.parse(
            'wss://relay.example.com/apollo/v2/app/mbx-123?device_id=dev-456',
          ),
        ),
      );
    });

    test('should build ws app URI from http base URL with challenge_id', () {
      final target = RelayConnectionTarget.pairing(
        relayUri: Uri.parse('http://127.0.0.1:8080'),
        mailboxId: 'mbx-local',
        challengeId: 'q83vEjRWeJCrze8SNFZ4kA',
      );

      expect(
        target.toWebSocketUri(),
        equals(
          Uri.parse(
            'ws://127.0.0.1:8080/v2/app/mbx-local'
            '?challenge_id=q83vEjRWeJCrze8SNFZ4kA',
          ),
        ),
      );
    });

    test('should reject blank mailboxId', () {
      expect(
        () => RelayConnectionTarget.device(
          relayUri: Uri.parse('ws://127.0.0.1:8080'),
          mailboxId: '   ',
          deviceId: 'dev-1',
        ),
        throwsArgumentError,
      );
    });

    test('should reject blank deviceId', () {
      expect(
        () => RelayConnectionTarget.device(
          relayUri: Uri.parse('ws://127.0.0.1:8080'),
          mailboxId: 'mbx-1',
          deviceId: '  ',
        ),
        throwsArgumentError,
      );
    });

    test('should reject blank challengeId', () {
      expect(
        () => RelayConnectionTarget.pairing(
          relayUri: Uri.parse('ws://127.0.0.1:8080'),
          mailboxId: 'mbx-1',
          challengeId: '',
        ),
        throwsArgumentError,
      );
    });

    test('should reject unsupported relay URI scheme', () {
      final target = RelayConnectionTarget.device(
        relayUri: Uri.parse('ftp://relay.example.com'),
        mailboxId: 'mbx-1',
        deviceId: 'dev-1',
      );

      expect(target.toWebSocketUri, throwsArgumentError);
    });
  });

  group('MessageServerEvent', () {
    test('should distinguish omitted steps from clearing activity', () {
      const omitted = MessageServerEvent(
        conversationId: 'conv-1',
        role: RpcMessageRole.assistant,
        content: 'Done',
        timestampMs: 42,
      );
      const cleared = MessageServerEvent(
        conversationId: 'conv-1',
        role: RpcMessageRole.assistant,
        content: 'Done',
        timestampMs: 42,
        steps: [],
      );

      expect(omitted, isNot(equals(cleared)));
      expect(cleared, isNot(equals(omitted)));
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

    test('should only report Live when Hermes says it can start it', () {
      const hello = {
        'protocol_version': 3,
        'plugin_version': '0.1.0',
        'min_protocol_version': 3,
        'max_protocol_version': 3,
      };
      HelloInfo info(Map<String, dynamic> json) =>
          helloInfoFromWire(HelloResult.fromJson(json));

      expect(info(hello).canStartLive, isFalse);
      expect(info({...hello, 'can_start_live': true}).canStartLive, isTrue);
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

    test('should map SendResult wire DTO to SendReceipt domain model', () {
      final wire = SendResult(
        conversationId: 'conv-1',
        clientMessageId: 'msg-1',
        deduplicated: true,
      );

      expect(
        sendReceiptFromWire(wire),
        equals(
          const SendReceipt(
            conversationId: 'conv-1',
            clientMessageId: 'msg-1',
            deduplicated: true,
          ),
        ),
      );
    });

    test('should map StopResult wire DTO to StopReceipt domain model', () {
      final wire = StopResult(conversationId: 'conv-1', stopped: true);

      expect(
        stopReceiptFromWire(wire),
        equals(const StopReceipt(conversationId: 'conv-1', stopped: true)),
      );
    });

    test('should parse turn, message, and delta server notifications into '
        'typed domain events', () {
      final turnEvent = parseServerEvents(
        method: 'turn',
        rawParams: {
          'conversation_id': 'conv-1',
          'status': 'started',
          'timestamp_ms': 1700000000000,
          'client_message_id': 'msg-1',
          'error': null,
        },
      );
      expect(
        turnEvent.single,
        equals(
          const TurnServerEvent(
            conversationId: 'conv-1',
            status: RpcTurnStatus.started,
            timestampMs: 1700000000000,
            clientMessageId: 'msg-1',
          ),
        ),
      );

      final messageEvent = parseServerEvents(
        method: 'message',
        rawParams: {
          'conversation_id': 'conv-1',
          'role': 'assistant',
          'content': 'Hello from Hermes! 🤖',
          'timestamp_ms': 1700000001000,
          'message_id': 7,
          'client_message_id': null,
        },
      );
      expect(
        messageEvent.single,
        equals(
          const MessageServerEvent(
            conversationId: 'conv-1',
            role: RpcMessageRole.assistant,
            content: 'Hello from Hermes! 🤖',
            timestampMs: 1700000001000,
            messageId: 7,
          ),
        ),
      );

      final deltaEvent = parseServerEvents(
        method: 'delta',
        rawParams: {
          'conversation_id': 'conv-1',
          'delta': 'Hello 🌍 ',
          'timestamp_ms': 1700000001500,
          'reset': true,
        },
      );
      expect(
        deltaEvent.single,
        equals(
          const DeltaServerEvent(
            conversationId: 'conv-1',
            delta: 'Hello 🌍 ',
            timestampMs: 1700000001500,
            reset: true,
          ),
        ),
      );
    });

    test('should drop turn, message, or delta events with unknown enum values '
        'or malformed payloads instead of throwing', () {
      expect(
        parseServerEvents(
          method: 'turn',
          rawParams: {
            'conversation_id': 'conv-1',
            'status': 'future_unknown_status',
            'timestamp_ms': 1700000000000,
            'client_message_id': null,
            'error': null,
          },
        ),
        isEmpty,
      );
      expect(
        parseServerEvents(
          method: 'message',
          rawParams: {
            'conversation_id': 'conv-1',
            'role': 'system',
            'content': 'ignored',
            'timestamp_ms': 1700000000000,
            'message_id': 1,
            'client_message_id': null,
          },
        ),
        isEmpty,
      );
      expect(
        parseServerEvents(
          method: 'delta',
          rawParams: {
            'conversation_id': 'conv-1',
            'delta': 123,
            'timestamp_ms': 1700000000000,
            'reset': false,
          },
        ),
        isEmpty,
      );
      expect(
        parseServerEvents(method: 'turn', rawParams: 'not-a-map'),
        isEmpty,
      );
    });

    test(
      'should drop the whole activity batch if a later step is malformed',
      () {
        final events = parseServerEvents(
          method: 'activity',
          rawParams: {
            'steps': [
              {
                'conversation_id': 'conv-1',
                'step_id': 's1',
                'kind': 'thought',
                'status': 'running',
                'timestamp_ms': 1700000000000,
              },
              {'step_id': 's2'},
            ],
          },
        );

        expect(events, isEmpty);
      },
    );

    test('should retain an unknown event even without object params', () {
      final event =
          parseServerEvents(
                method: 'future_event',
                rawParams: ['unexpected'],
              ).single
              as UnknownServerEvent;

      expect(event.method, 'future_event');
      expect(event.params, isEmpty);
    });

    test('should map unauthorized and gateway_unavailable error reasons', () {
      final unauth = mapRpcErrorToDomain(
        code: -32003,
        message: 'Unauthorized',
        data: {
          'reason': 'unauthorized',
          'details': 'paired device authentication required',
          'min_protocol_version': null,
          'max_protocol_version': null,
        },
      );
      expect(unauth, isA<UnauthorizedRpcException>());
      expect(unauth.message, equals('paired device authentication required'));

      final unavailable = mapRpcErrorToDomain(
        code: -32004,
        message: 'Gateway unavailable',
        data: {
          'reason': 'gateway_unavailable',
          'details': 'Hermes is restarting',
          'min_protocol_version': null,
          'max_protocol_version': null,
        },
      );
      expect(unavailable, isA<GatewayUnavailableRpcException>());
      expect(unavailable.message, equals('Hermes is restarting'));
    });

    test('should recognise a plugin that does not know the request', () {
      final mapped = mapRpcErrorToDomain(
        code: -32601,
        message: 'Method not found',
        data: 'look_at_screen',
      );

      expect(mapped, isA<UnknownMethodRpcException>());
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
