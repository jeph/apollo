import 'dart:io';

import 'package:apollo/rpc/data/wire_types.g.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Wire schema codegen sync', () {
    test(
      'should keep wire_types.g.dart in sync with wire_schema.json',
      () async {
        final result = await Process.run('dart', [
          'run',
          'tool/generate_wire_types.dart',
          '--check',
        ]);

        expect(
          result.exitCode,
          equals(0),
          reason: '${result.stdout}\n${result.stderr}',
        );
      },
    );

    test('should round-trip HelloResult with Unicode, quotes, line breaks, and '
        'ignore unknown fields', () {
      final rawJson = <String, dynamic>{
        'protocol_version': 1,
        'plugin_version': '0.1.0-🚀\n"quoted"',
        'min_protocol_version': 1,
        'max_protocol_version': 2,
        'future_unknown_field': {'nested': true},
      };

      final parsed = HelloResult.fromJson(rawJson);

      expect(parsed.protocolVersion, equals(1));
      expect(parsed.pluginVersion, equals('0.1.0-🚀\n"quoted"'));
      expect(parsed.minProtocolVersion, equals(1));
      expect(parsed.maxProtocolVersion, equals(2));
      expect(
        parsed.toJson(),
        equals({
          'protocol_version': 1,
          'plugin_version': '0.1.0-🚀\n"quoted"',
          'min_protocol_version': 1,
          'max_protocol_version': 2,
        }),
      );
    });

    test('should distinguish null from an empty multi-select answer', () {
      const single = {
        'prompt_id': 'prompt-1',
        'conversation_id': 'thread-1',
        'choice': 'Café',
        'choices': null,
        'provider': null,
        'text': null,
        'skip': false,
        'cancel': false,
      };
      final empty = {...single, 'choice': null, 'choices': <String>[]};
      expect(RespondParams.fromJson(single).toJson(), single);
      expect(RespondParams.fromJson(empty).toJson(), empty);
    });

    test('should omit empty uploads and unused upload fields', () {
      const base = {
        'conversation_id': 'thread',
        'client_message_id': 'post',
        'text': 'Résumé',
      };
      final empty = SendParams.fromJson({...base, 'attachments': <Object?>[]});
      expect(empty.toJson(), base);

      const staged = {
        ...base,
        'attachments': [
          {
            'name': 'résumé.txt',
            'mime_type': 'text/plain',
            'size_bytes': 12,
            'inline_image': false,
          },
        ],
      };
      expect(SendParams.fromJson(staged).toJson(), staged);
    });

    test('should reject a sync snapshot with a missing inbox', () {
      expect(
        () => SyncResult.fromJson({
          'conversation_cursor': 'epoch:0',
          'inbox_revision': 0,
          'reset_conversations': true,
          'deleted_conversation_ids': <String>[],
          'closed_prompt_ids': <String>[],
          'conversations': <Object?>[],
          'prompts': <Object?>[],
        }),
        throwsA(isA<TypeError>()),
      );
    });

    test('should round-trip send, turn, and message wire models with Unicode '
        'and nullable fields', () {
      final sendParams = SendParams.fromJson({
        'conversation_id': 'conv-alpha',
        'client_message_id': 'msg-1',
        'text': 'Hello 🚀\n```dart\nprint("café");\n```',
        'future_field': 123,
      });
      expect(
        sendParams.toJson(),
        equals({
          'conversation_id': 'conv-alpha',
          'client_message_id': 'msg-1',
          'text': 'Hello 🚀\n```dart\nprint("café");\n```',
        }),
      );

      final sendResult = SendResult.fromJson({
        'conversation_id': 'conv-alpha',
        'client_message_id': 'msg-1',
        'deduplicated': true,
      });
      expect(sendResult.deduplicated, isTrue);

      final turnEvent = TurnEventParams.fromJson({
        'conversation_id': 'conv-alpha',
        'status': 'failed',
        'timestamp_ms': 1700000000000,
        'client_message_id': 'msg-1',
        'error': 'rate limit hit ⚠️',
      });
      expect(turnEvent.status, equals(WireTurnStatus.FAILED));
      expect(turnEvent.error, equals('rate limit hit ⚠️'));

      final messageEvent = MessageEventParams.fromJson({
        'conversation_id': 'conv-alpha',
        'role': 'assistant',
        'content': 'Reply 日本語 & "quotes"',
        'timestamp_ms': 1700000001000,
        'message_id': 42,
        'client_message_id': null,
      });
      expect(messageEvent.role, equals(WireMessageRole.ASSISTANT));
      expect(messageEvent.messageId, equals(42));
      expect(messageEvent.clientMessageId, isNull);

      final stopParams = StopParams.fromJson({
        'conversation_id': 'conv-alpha',
        'unknown_field': true,
      });
      expect(stopParams.toJson(), equals({'conversation_id': 'conv-alpha'}));

      final stopResult = StopResult.fromJson({
        'conversation_id': 'conv-alpha',
        'stopped': true,
      });
      expect(stopResult.stopped, isTrue);

      final deltaEvent = DeltaEventParams.fromJson({
        'conversation_id': 'conv-alpha',
        'delta': 'Streaming 🚀\nline 2',
        'timestamp_ms': 1700000001500,
        'reset': true,
      });
      expect(deltaEvent.delta, equals('Streaming 🚀\nline 2'));
      expect(deltaEvent.reset, isTrue);
    });
  });
}
