import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:apollo/rpc/data/rpc_message_codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Messages with file bytes', () {
    final random = Random(7);
    for (final (description, data) in [
      ('no bytes', Uint8List(0)),
      ('only the separator', Uint8List(1)),
      ('leading zeros', Uint8List.fromList([0, 0, 1])),
      ('something like JSON', utf8.encode('{"data":"\u0000"}')),
      ('every byte', Uint8List.fromList(List.generate(256, (i) => i))),
      (
        'a full chunk',
        Uint8List.fromList(
          List.generate(256 * 1024, (_) => random.nextInt(256)),
        ),
      ),
    ]) {
      for (final field in ['params', 'result']) {
        test('should restore $description next to the $field', () {
          final message = {
            'jsonrpc': '2.0',
            'id': 1,
            field: {'name': '東京\u0000🚆.bin', 'data': data, 'offset': 7},
          };

          expect(decodeRpcMessage(encodeRpcMessage(message)), message);
        });
      }
    }

    test('should only send the part of a buffer that a view shows', () {
      final file = Uint8List.fromList([1, 2, 3, 4, 5]);

      final encoded = encodeRpcMessage({
        'params': {'data': Uint8List.sublistView(file, 1, 3), 'offset': 1},
      });

      expect(encoded, [...utf8.encode('{"params":{"offset":1}}'), 0, 2, 3]);
    });

    for (final message in [
      '\u0000',
      '\u0000abc',
      '[]\u0000abc',
      '{"id":1}\u0000abc',
      '{"params":[1]}\u0000abc',
      '{"params":{"offset":0}\u0000abc',
      '{"params":{"offset":0}}abc',
    ]) {
      test('should refuse ${jsonEncode(message)}', () {
        expect(
          () => decodeRpcMessage(utf8.encode(message)),
          throwsFormatException,
        );
      });
    }
  });

  test('should send messages without bytes as ordinary JSON', () {
    final message = {
      'method': 'message',
      'params': {'content': 'a\u0000b 日本語 🚀', 'data': 'text'},
    };

    final encoded = encodeRpcMessage(message);

    expect(encoded, isNot(contains(0)));
    expect(jsonDecode(utf8.decode(encoded)), message);
    expect(decodeRpcMessage(encoded), message);
  });
}
