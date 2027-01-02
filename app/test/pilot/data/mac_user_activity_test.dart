import 'package:apollo/pilot/data/mac_user_activity.dart';
import 'package:apollo/pilot/domain/user_activity.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MacUserActivity', () {
    const channel = EventChannel('apollo/user-activity');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    void onListen(void Function(MockStreamHandlerEventSink events) send) =>
        messenger.setMockStreamHandler(
          channel,
          MockStreamHandler.inline(onListen: (_, events) => send(events)),
        );

    tearDown(() => messenger.setMockStreamHandler(channel, null));

    test('should say what the user did and when', () {
      onListen(
        (events) => events.success({'input': 'scroll', 'seconds': 12.25}),
      );

      expect(
        MacUserActivity(channel).actions,
        emits((
          input: UserInput.scroll,
          at: const Duration(seconds: 12, milliseconds: 250),
        )),
      );
    });

    test('should go on after the user allowed it', () {
      onListen(
        (events) => events
          ..error(code: 'notAllowed')
          ..success({'input': 'key', 'seconds': 1.0}),
      );

      expect(
        MacUserActivity(channel).actions,
        emitsInOrder([
          emitsError(UserActivityFailure.notAllowed),
          (input: UserInput.key, at: const Duration(seconds: 1)),
        ]),
      );
    });

    test('should tell a missing permission from other problems', () async {
      for (final (code, failure) in [
        ('notAllowed', UserActivityFailure.notAllowed),
        ('broken', UserActivityFailure.failed),
      ]) {
        onListen((events) => events.error(code: code));

        await expectLater(
          MacUserActivity(channel).actions,
          emitsError(failure),
        );
      }
    });
  });
}
