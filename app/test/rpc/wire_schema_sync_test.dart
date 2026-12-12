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

    test('should round-trip Unicode, quotes, and line breaks and ignore '
        'unknown fields', () {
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
  });
}
