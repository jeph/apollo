import 'dart:async';

import 'package:apollo/live/data/android_screen_share.dart';
import 'package:apollo/live/domain/screen_share.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AndroidScreenShare', () {
    const channel = MethodChannel('apollo/live-screen');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final jpeg = Uint8List.fromList([0xff, 0xd8, 7]);
    late AndroidScreenShare screen;
    late List<String> calls;
    late List<ScreenShareEvent> events;

    void answer(FutureOr<Object?> Function(String method) answer) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return await answer(call.method);
      });
    }

    Future<void> send(String method, [Object? arguments]) =>
        messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall(method, arguments)),
          null,
        );

    Future<StreamSubscription<ScreenShareEvent>> share() async {
      final subscription = screen.share().listen(events.add);
      await pumpEventQueue();
      return subscription;
    }

    setUp(() {
      calls = [];
      events = [];
      screen = AndroidScreenShare(channel);
      answer((_) => null);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      addTearDown(() => channel.setMethodCallHandler(null));
    });

    test('should report what the screen shows until it ends', () async {
      await share();
      await send('seen', jpeg);
      await send('changed');
      await send('seen', 'blocked');
      await send('seen', 'hidden');
      await send('ended', 'locked');
      await send('changed');
      await pumpEventQueue();

      expect(events, [
        const ScreenShareStarted(),
        isA<ScreenPicture>().having((look) => look.jpeg, 'jpeg', jpeg),
        const ScreenChanged(),
        const ScreenUnseen(ScreenObstacle.blocked),
        const ScreenUnseen(ScreenObstacle.hidden),
        const ScreenShareEnded(ScreenShareEnding.locked),
      ]);
      expect(calls, ['start']);
    });

    for (final (reply, reason) in [
      ('declined', ScreenShareRefusal.declined),
      ('background', ScreenShareRefusal.background),
      ('something new', ScreenShareRefusal.unavailable),
    ]) {
      test('should refuse with $reason when Android says $reply', () async {
        answer((_) => reply);

        expect(await screen.share().toList(), [ScreenShareRefused(reason)]);
      });
    }

    test('should refuse on phones that have no Live', () async {
      messenger.setMockMethodCallHandler(channel, null);

      expect(await screen.share().toList(), const [
        ScreenShareRefused(ScreenShareRefusal.unavailable),
      ]);
    });

    test('should stop when cancelled while Android still asks', () async {
      final asking = Completer<String?>();
      answer((method) => method == 'start' ? asking.future : null);
      final subscription = await share();

      await subscription.cancel();
      asking.complete('declined');
      await pumpEventQueue();

      expect(calls, ['start', 'stop']);
      expect(events, isEmpty);
    });

    test('should look at the screen when asked', () async {
      answer((method) => method == 'look' ? jpeg : null);
      await share();

      expect(
        await screen.look(),
        isA<ScreenPicture>().having((look) => look.jpeg, 'jpeg', jpeg),
      );
    });

    test('should not hand over a picture once sharing has ended', () async {
      final picture = Completer<Object?>();
      answer((method) => method == 'look' ? picture.future : null);
      await share();
      final look = screen.look();

      await send('ended', 'stopped');
      picture.complete(jpeg);

      expect(await look, isNull);
    });

    test('should end the first share when a second one starts', () async {
      final first = screen.share().toList();
      await pumpEventQueue();

      await share();

      expect(await first, const [ScreenShareStarted()]);
      expect(events, const [ScreenShareStarted()]);
      expect(calls, ['start', 'start']);
    });

    test('should have nothing to look at while nothing is shared', () async {
      answer((method) => method == 'look' ? jpeg : null);
      final subscription = await share();
      await subscription.cancel();

      expect(await screen.look(), isNull);
      expect(calls, ['start', 'stop']);
    });
  });
}
