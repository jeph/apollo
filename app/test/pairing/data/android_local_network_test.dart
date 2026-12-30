import 'package:apollo/pairing/data/android_local_network.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AndroidLocalNetwork', () {
    const channel = MethodChannel('apollo/local-network');
    const localNetwork = AndroidLocalNetwork(channel);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('should pass on what the user answered', () async {
      final calls = <(String, Object?)>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add((call.method, call.arguments));
        return call.method == 'openSettings';
      });

      expect(await localNetwork.request('hermes.local'), isFalse);
      expect(await localNetwork.openSettings(), isTrue);
      expect(calls, [('request', 'hermes.local'), ('openSettings', null)]);
    });

    test('should not take it for a refusal when Android could not ask', () {
      messenger.setMockMethodCallHandler(
        channel,
        (_) => throw PlatformException(code: 'unavailable'),
      );

      expect(localNetwork.request('hermes.local'), completion(isTrue));
    });
  });
}
