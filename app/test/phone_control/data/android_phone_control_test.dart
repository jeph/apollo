import 'dart:async';

import 'package:apollo/phone_control/data/android_phone_control.dart';
import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AndroidPhoneControl', () {
    const channel = MethodChannel('apollo/control');
    const done = {'app': null, 'target': null, 'elements': null};
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late AndroidPhoneControl control;
    late List<MethodCall> calls;

    void answer(FutureOr<Object?> Function() result) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return await result();
      });
    }

    Future<void> send(String method) => messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall(method)),
      null,
    );

    Future<PhoneActionResult> goBack() => control.perform(
      const PressKeyAction(PhoneKey.back),
      task: 'task-1',
      confirmSensitive: true,
    );

    Matcher throwsFailure(
      PhoneControlError error, {
      String? detail,
      String? app,
      String? elements,
    }) => throwsA(
      isA<PhoneControlFailure>()
          .having((failure) => failure.error, 'error', error)
          .having((failure) => failure.detail, 'detail', detail)
          .having((failure) => failure.app, 'app', app)
          .having((failure) => failure.elements, 'elements', elements),
    );

    setUp(() {
      calls = [];
      control = AndroidPhoneControl(channel);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    });

    for (final (action, arguments) in <(PhoneAction, Map<String, Object?>)>[
      (const OpenAppAction('Gmail'), {'kind': 'open_app', 'app': 'Gmail'}),
      (
        const OpenLinkAction('https://example.com/ü'),
        {'kind': 'open_link', 'link': 'https://example.com/ü'},
      ),
      (
        const TapElementAction(12, TapGesture.tap),
        {'kind': 'tap', 'element': 12, 'gesture': 'tap'},
      ),
      (
        const TapElementAction(12, TapGesture.doubleTap),
        {'kind': 'tap', 'element': 12, 'gesture': 'double_tap'},
      ),
      (
        const TapPointAction((x: 30, y: 40), TapGesture.longPress),
        {'kind': 'tap', 'x': 30, 'y': 40, 'gesture': 'long_press'},
      ),
      (
        const TypeTextAction(
          'Hi 👋',
          element: null,
          replace: false,
          submit: true,
        ),
        {'kind': 'type', 'text': 'Hi 👋', 'replace': false, 'submit': true},
      ),
      (
        const TypeTextAction('Hi', element: 3, replace: true, submit: false),
        {
          'kind': 'type',
          'text': 'Hi',
          'element': 3,
          'replace': true,
          'submit': false,
        },
      ),
      (
        const ScrollAction(ScrollDirection.up, element: null),
        {'kind': 'scroll', 'direction': 'up'},
      ),
      (
        const ScrollAction(ScrollDirection.down, element: 5),
        {'kind': 'scroll', 'direction': 'down', 'element': 5},
      ),
      (
        const ScrollAction(ScrollDirection.left, element: 5),
        {'kind': 'scroll', 'direction': 'left', 'element': 5},
      ),
      (
        const ScrollAction(ScrollDirection.right, element: 5),
        {'kind': 'scroll', 'direction': 'right', 'element': 5},
      ),
      (
        const SwipeAction(from: (x: 1, y: 2), to: (x: 3, y: 4), hold: true),
        {'kind': 'swipe', 'x': 1, 'y': 2, 'toX': 3, 'toY': 4, 'hold': true},
      ),
      (
        const PressKeyAction(PhoneKey.back),
        {'kind': 'press_key', 'key': 'back'},
      ),
      (
        const PressKeyAction(PhoneKey.home),
        {'kind': 'press_key', 'key': 'home'},
      ),
      (
        const PressKeyAction(PhoneKey.recents),
        {'kind': 'press_key', 'key': 'recents'},
      ),
      (
        const PressKeyAction(PhoneKey.enter),
        {'kind': 'press_key', 'key': 'enter'},
      ),
      (
        const PressKeyAction(PhoneKey.notifications),
        {'kind': 'press_key', 'key': 'notifications'},
      ),
      (
        const PressKeyAction(PhoneKey.quickSettings),
        {'kind': 'press_key', 'key': 'quick_settings'},
      ),
      (
        const PerformElementAction(4, 'Archive', value: null),
        {'kind': 'perform', 'element': 4, 'name': 'Archive'},
      ),
      (
        const PerformElementAction(6, 'Set value', value: '70'),
        {'kind': 'perform', 'element': 6, 'name': 'Set value', 'value': '70'},
      ),
    ]) {
      test('should send $arguments', () async {
        answer(() => done);

        await control.perform(action, task: 'task-1', confirmSensitive: false);

        expect(calls, [
          isMethodCall(
            'perform',
            arguments: {
              'task': 'task-1',
              'confirmSensitive': false,
              ...arguments,
            },
          ),
        ]);
      });
    }

    test('should return the screen after an action', () async {
      answer(
        () => {
          'app': 'Gmail',
          'target': 'Archive',
          'elements': '[7] button "Undo"',
        },
      );

      expect(await goBack(), (
        app: 'Gmail',
        target: 'Archive',
        elements: '[7] button "Undo"',
      ));
    });

    for (final (code, error) in [
      ('closed', PhoneControlError.closed),
      ('stopped', PhoneControlError.stopped),
      ('off', PhoneControlError.off),
      ('declined', PhoneControlError.declined),
      ('expired', PhoneControlError.expired),
      ('forbidden', PhoneControlError.forbidden),
      ('stale', PhoneControlError.stale),
      ('not_found', PhoneControlError.notFound),
      ('failed', PhoneControlError.failed),
      ('interrupted', PhoneControlError.interrupted),
      ('something_new', PhoneControlError.failed),
    ]) {
      test('should report $code as $error with the current screen', () async {
        answer(
          () => throw PlatformException(
            code: code,
            details: {
              'app': 'Gmail',
              'elements': '[8] button "Send"',
              'detail': 'Element 7 is gone',
            },
          ),
        );

        await expectLater(
          goBack(),
          throwsFailure(
            error,
            detail: 'Element 7 is gone',
            app: 'Gmail',
            elements: '[8] button "Send"',
          ),
        );
      });
    }

    test('should report an error that has no details', () async {
      answer(() => throw PlatformException(code: 'stopped'));

      await expectLater(goBack(), throwsFailure(PhoneControlError.stopped));
    });

    test('should describe the screen for a task', () async {
      answer(() => {'app': null, 'elements': '[1] button "OK"'});

      expect(await control.describe(task: 'task-2'), (
        app: null,
        elements: '[1] button "OK"',
      ));
      expect(calls, [
        isMethodCall('describe', arguments: {'task': 'task-2'}),
      ]);
    });

    test('should describe nothing when there is nothing to read', () async {
      answer(() => null);

      expect(await control.describe(task: 'task-2'), isNull);
    });

    test('should list the allowed apps', () async {
      answer(
        () => [
          {'package': 'com.google.android.gm', 'label': 'Gmail'},
          {'package': 'org.example.notes', 'label': 'Notizen'},
        ],
      );

      expect(await control.allowedApps(), [
        (package: 'com.google.android.gm', label: 'Gmail'),
        (package: 'org.example.notes', label: 'Notizen'),
      ]);
      expect(calls, [isMethodCall('allowedApps', arguments: null)]);
    });

    test('should forget an app by its package', () async {
      answer(() => null);

      await control.forgetApp('org.example.notes');

      expect(calls, [
        isMethodCall('forgetApp', arguments: {'package': 'org.example.notes'}),
      ]);
    });

    for (final (method, invoke) in <(String, Future<void> Function())>[
      ('openAccessibilitySettings', () => control.openAccessibilitySettings()),
      ('openAppInfo', () => control.openAppInfo()),
      ('end', () => control.end()),
    ]) {
      test('should call $method without arguments', () async {
        answer(() => null);

        await invoke();

        expect(calls, [isMethodCall(method, arguments: null)]);
      });
    }

    test('should fail when Android has no such settings screen', () async {
      answer(() => throw PlatformException(code: 'unavailable'));

      await expectLater(
        control.openAccessibilitySettings(),
        throwsFailure(PhoneControlError.failed),
      );
    });

    test('should return the state Android reports', () async {
      answer(() => {'supported': true, 'enabled': true});

      expect(await control.state(), (supported: true, enabled: true));
      expect(calls, [isMethodCall('state', arguments: null)]);
    });

    test('should fail when Android cannot tell the state', () async {
      answer(() => throw PlatformException(code: 'error'));

      await expectLater(
        control.state(),
        throwsFailure(PhoneControlError.failed),
      );
    });

    test('should be unsupported where the channel is missing', () async {
      expect(await control.state(), (supported: false, enabled: false));
    });

    test('should fail an action where the channel is missing', () async {
      await expectLater(goBack(), throwsFailure(PhoneControlError.failed));
    });

    test('should report changes only while someone listens', () async {
      var changes = 0;
      final subscription = control.changes.listen((_) => changes++);
      await send('changed');
      await send('something_else');
      await pumpEventQueue();
      expect(changes, 1);

      await subscription.cancel();
      await send('changed');
      await pumpEventQueue();

      expect(changes, 1);
    });
  });
}
