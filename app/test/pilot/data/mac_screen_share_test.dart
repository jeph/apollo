@TestOn('mac-os || windows')
library;

import 'dart:async';

import 'package:apollo/pilot/data/mac_screen_share.dart';
import 'package:apollo/pilot/domain/screen_share.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MacScreenShare', () {
    const channel = MethodChannel('apollo/screen-share');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late List<String> calls;
    late MacScreenShare share;
    late Completer<void> preparation;

    void answer(Object? Function(MethodCall call) answer) =>
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          return answer(call);
        });

    setUp(() {
      calls = [];
      preparation = Completer()..complete();
      share = MacScreenShare(
        channel,
        prepareWebRtc: () {
          calls.add('WebRTC');
          return preparation.future;
        },
      );
    });
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('should start with the picture of a display', () async {
      Object? arguments;
      answer((call) {
        if (call.method == 'size') return {'width': 3024, 'height': 1964};
        arguments = call.arguments;
        return 'track';
      });

      final size = await share.sizeOf('laptop');

      expect(size, (width: 3024, height: 1964));
      expect(await share.start('laptop', size), 'track');
      expect(
        arguments,
        allOf(
          containsPair('display', 'laptop'),
          containsPair('width', 3024),
          containsPair('height', 1964),
        ),
      );
      expect(calls, ['size', 'WebRTC', 'start']);
    });

    test('should not start anymore when stopped while it prepares', () async {
      preparation = Completer();
      answer((_) => null);
      final start = share.start('laptop', (width: 100, height: 100));
      final failed = expectLater(start, throwsA(ScreenShareFailure.failed));

      await share.stop();
      preparation.complete();

      await failed;
      expect(calls, ['WebRTC', 'stop']);
    });

    for (final (code, failure) in [
      ('refused', ScreenShareFailure.refused),
      ('something new', ScreenShareFailure.failed),
    ]) {
      test('should report $failure when macOS says $code', () async {
        answer((_) => throw PlatformException(code: code));

        await expectLater(
          share.start('laptop', (width: 100, height: 100)),
          throwsA(failure),
        );
      });
    }

    test('should tell why sharing ended', () async {
      final ends = <ScreenShareFailure>[];
      share.ends.listen(ends.add);

      for (final reason in ['stopped', 'failed']) {
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall('ended', reason)),
          null,
        );
      }

      expect(ends, [ScreenShareFailure.stopped, ScreenShareFailure.failed]);
    });
  });
}
