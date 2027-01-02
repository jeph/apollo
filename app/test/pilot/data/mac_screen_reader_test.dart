import 'dart:async';

import 'package:apollo/pilot/data/mac_screen_reader.dart';
import 'package:apollo/pilot/domain/screen_reader.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MacScreenReader', () {
    const channel = MethodChannel('apollo/screen-reader');
    const reader = MacScreenReader(channel);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('should read the lines of a display', () async {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => switch ((call.method, call.arguments)) {
          ('read', 'laptop') => {
            'frontApp': 'Notizen',
            'lines': [
              {
                'text': 'Einkaufen',
                'left': 10.0,
                'top': 20.5,
                'right': 90.0,
                'bottom': 36.0,
              },
            ],
          },
          _ => null,
        },
      );

      final text = await reader.read('laptop');

      expect(text.frontApp, 'Notizen');
      expect(text.lines, const [
        ScreenLine('Einkaufen', (left: 10, top: 20.5, right: 90, bottom: 36)),
      ]);
    });

    for (final (code, failure) in [
      ('notAllowed', ScreenReaderFailure.notAllowed),
      ('something new', ScreenReaderFailure.failed),
    ]) {
      test('should report $failure when macOS says $code', () async {
        messenger.setMockMethodCallHandler(
          channel,
          (_) => throw PlatformException(code: code),
        );

        await expectLater(reader.read('laptop'), throwsA(failure));
      });
    }

    testWidgets('should give up while the Mac still prepares itself', (
      tester,
    ) async {
      messenger.setMockMethodCallHandler(
        channel,
        (_) => Completer<Object?>().future,
      );
      ScreenReaderFailure? failure;
      unawaited(
        reader
            .read('laptop')
            .then<void>(
              (_) {},
              onError: (Object error) => failure = error as ScreenReaderFailure,
            ),
      );

      await tester.pump(const Duration(seconds: 11));

      expect(failure, ScreenReaderFailure.failed);
    });
  });
}
