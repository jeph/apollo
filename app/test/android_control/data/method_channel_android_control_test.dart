import 'dart:async';

import 'package:apollo/android_control/data/method_channel_android_control.dart';
import 'package:apollo/android_control/domain/android_control.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MethodChannelAndroidControl', () {
    const channel = MethodChannel('apollo/control');
    const done = {'app': null, 'target': null, 'elements': '[1] button "OK"'};
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late MethodChannelAndroidControl control;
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

    Future<AndroidActionResult> goBack() =>
        control.perform(const PressKeyAction(AndroidKey.back), task: 'task-1');

    Matcher throwsFailure(
      AndroidControlError error, {
      String? detail,
      String? app,
      String? elements,
    }) => throwsA(
      isA<AndroidControlFailure>()
          .having((failure) => failure.error, 'error', error)
          .having((failure) => failure.detail, 'detail', detail)
          .having((failure) => failure.app, 'app', app)
          .having((failure) => failure.elements, 'elements', elements),
    );

    setUp(() {
      calls = [];
      control = MethodChannelAndroidControl(channel);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    });

    for (final (action, arguments) in <(AndroidAction, Map<String, Object?>)>[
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
        const PinchAction(
          element: null,
          point: (x: 1, y: 2),
          scalePercent: 250,
          rotation: -90,
        ),
        {'kind': 'pinch', 'x': 1, 'y': 2, 'scalePercent': 250, 'rotation': -90},
      ),
      (
        const PinchAction(
          element: 5,
          point: null,
          scalePercent: 50,
          rotation: 0,
        ),
        {'kind': 'pinch', 'element': 5, 'scalePercent': 50, 'rotation': 0},
      ),
      (
        const PressKeyAction(AndroidKey.back),
        {'kind': 'press_key', 'key': 'back'},
      ),
      (
        const PressKeyAction(AndroidKey.home),
        {'kind': 'press_key', 'key': 'home'},
      ),
      (
        const PressKeyAction(AndroidKey.recents),
        {'kind': 'press_key', 'key': 'recents'},
      ),
      (
        const PressKeyAction(AndroidKey.enter),
        {'kind': 'press_key', 'key': 'enter'},
      ),
      (
        const PressKeyAction(AndroidKey.notifications),
        {'kind': 'press_key', 'key': 'notifications'},
      ),
      (
        const PressKeyAction(AndroidKey.quickSettings),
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

        await control.perform(action, task: 'task-1');

        expect(calls, [
          isMethodCall('perform', arguments: {'task': 'task-1', ...arguments}),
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
      ('closed', AndroidControlError.closed),
      ('stopped', AndroidControlError.stopped),
      ('off', AndroidControlError.off),
      ('expired', AndroidControlError.expired),
      ('forbidden', AndroidControlError.forbidden),
      ('stale', AndroidControlError.stale),
      ('not_found', AndroidControlError.notFound),
      ('failed', AndroidControlError.failed),
      ('interrupted', AndroidControlError.interrupted),
      ('something_new', AndroidControlError.failed),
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

      await expectLater(goBack(), throwsFailure(AndroidControlError.stopped));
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
        throwsFailure(AndroidControlError.failed),
      );
    });

    test('should return the state Android reports', () async {
      answer(() => {'enabled': true});

      expect(await control.state(), (enabled: true));
      expect(calls, [isMethodCall('state', arguments: null)]);
    });

    test('should fail when Android cannot tell the state', () async {
      answer(() => throw PlatformException(code: 'error'));

      await expectLater(
        control.state(),
        throwsFailure(AndroidControlError.failed),
      );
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
