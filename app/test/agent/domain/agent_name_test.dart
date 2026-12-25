import 'package:apollo/agent/domain/agent_name.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Naming the agent', () {
    for (final (raw, name) in [
      ('Jarvis', 'Jarvis'),
      ('  Señor \n\t Bot ', 'Señor Bot'),
      ('執事 🤖', '執事 🤖'),
      ('J.A.R.V.I.S.', 'J.A.R.V.I.S.'),
    ]) {
      test('should call it "$name"', () {
        expect(customAgentName(raw), name);
      });
    }

    for (final raw in ['', ' \n ', 'Apollo', ' Apollo ']) {
      test('should keep the default for ${raw.length} letters "$raw"', () {
        expect(customAgentName(raw), isNull);
      });
    }

    test('should cut a long name without a blank at its end', () {
      expect(customAgentName('${'x' * 31} yz'), 'x' * 31);
    });

    test('should never cut through an emoji', () {
      const family = '👨‍👩‍👧‍👦';

      expect(customAgentName(family * 5), family * 4);
    });
  });
}
