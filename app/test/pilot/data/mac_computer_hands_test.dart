import 'package:apollo/pilot/data/mac_computer_hands.dart';
import 'package:apollo/pilot/domain/computer_hands.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MacComputerHands', () {
    const channel = MethodChannel('apollo/computer-hands');
    const hands = MacComputerHands(channel);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <(String, Object?)>[];
    String? problem;

    setUp(() {
      calls.clear();
      problem = null;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add((call.method, call.arguments));
        if (problem case final code?) throw PlatformException(code: code);
        return null;
      });
    });
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('should tell special keys from characters', () async {
      await hands.pressKey(SpecialKey.meta);
      await hands.pressKey(const CharacterKey('n'));

      expect(calls[0].$1, 'pressKey');
      expect(calls[0].$2, {'special': 'meta'});
      expect(calls[1].$2, {'character': 'n'});
    });

    test('should say why something did not work', () async {
      for (final failure in HandsFailure.values) {
        problem = failure.name;
        await expectLater(hands.type('a'), throwsA(failure));
      }
    });

    test('should fail without a reason for one it does not know', () async {
      problem = 'broken';

      await expectLater(hands.type('a'), throwsA(HandsFailure.failed));
    });
  });
}
