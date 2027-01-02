import 'package:apollo/desktop/data/mac_floating_windows.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/desktop/domain/file_drag.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const DisplayPlace _center = (display: 'laptop', point: (x: 300, y: 200));
const FloatingWindowSetup _pip = (
  window: AppWindow.pip,
  width: 160,
  height: 180,
  center: _center,
  clickable: [ClickableCircle(centerX: 80, centerY: 90, radius: 32)],
  mayTakeFocus: false,
  reportsOutsideClicks: true,
  hiddenFromPictures: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MacFloatingWindows', () {
    const channel = MethodChannel('apollo/floating-windows');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late List<MethodCall> calls;
    String? failure;

    setUp(() {
      calls = [];
      failure = null;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (failure case final code?) throw PlatformException(code: code);
        return null;
      });
    });
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    Future<void> focus(String window, {required bool focused}) =>
        messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(
            MethodCall('focus', {'window': window, 'focused': focused}),
          ),
          (_) {},
        );

    test('should open a window with everything that can not wait', () async {
      await MacFloatingWindows(channel).open(_pip);

      expect(calls, [
        isMethodCall(
          'open',
          arguments: {
            'window': 'pip',
            'order': AppWindow.pip.index,
            'width': 160.0,
            'height': 180.0,
            'center': {'display': 'laptop', 'x': 300.0, 'y': 200.0},
            'clickable': [
              {
                'left': 48.0,
                'top': 58.0,
                'width': 64.0,
                'height': 64.0,
                'cornerRadius': 32.0,
              },
            ],
            'mayTakeFocus': false,
            'reportsOutsideClicks': true,
            'hiddenFromPictures': true,
          },
        ),
      ]);
    });

    test('should say when Apollo can not open a second window', () {
      failure = 'unavailable';

      expect(
        MacFloatingWindows(channel).open(_pip),
        throwsA(FloatingWindowFailure.unavailable),
      );
    });

    test(
      'should report the keyboard only to the window that it is about',
      () async {
        final windows = MacFloatingWindows(channel);
        final pip = await windows.open(_pip);
        final sheet = await windows.open((
          window: AppWindow.sheet,
          width: 400,
          height: 500,
          center: _center,
          clickable: const [],
          mayTakeFocus: true,
          reportsOutsideClicks: true,
          hiddenFromPictures: false,
        ));
        final pipFocus = <bool>[];
        final sheetFocus = <bool>[];
        pip.focusChanges.listen(pipFocus.add);
        sheet.focusChanges.listen(sheetFocus.add);

        await focus('sheet', focused: true);
        await focus('sheet', focused: false);

        expect(sheetFocus, [true, false]);
        expect(pipFocus, isEmpty);
      },
    );

    test('should report a click outside a window', () async {
      final window = await MacFloatingWindows(channel).open(_pip);
      var clicks = 0;
      window.outsideClicks.listen((_) => clicks++);

      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          const MethodCall('outsideClick', {'window': 'pip'}),
        ),
        (_) {},
      );

      expect(clicks, 1);
    });

    test('should tell where files are dragged and dropped', () async {
      final window = await MacFloatingWindows(channel).open(_pip);
      final drags = <FileDrag>[];
      window.fileDrags.listen(drags.add);

      for (final drag in const <Map<String, Object>>[
        {'x': 20.0, 'y': 30.0},
        {},
        {
          'x': 21.0,
          'y': 30.0,
          'files': [
            {'path': '/notes.txt', 'folder': false},
          ],
        },
      ]) {
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(
            MethodCall('fileDrag', {'window': 'pip', ...drag}),
          ),
          (_) {},
        );
      }

      final [moved as FileDragMoved, left, dropped as FilesDropped] = drags;
      expect(moved.point, (x: 20, y: 30));
      expect(left, isA<FileDragLeft>());
      expect(dropped.point, (x: 21, y: 30));
      expect(dropped.files, [(path: '/notes.txt', isFolder: false)]);
    });

    test(
      'should not fail a frame when a window is moved as it closes',
      () async {
        final pip = await MacFloatingWindows(channel).open(_pip);
        failure = 'failed';

        pip.moveTo((display: 'laptop', point: (x: 310, y: 200)));
        await pumpEventQueue();

        expect(calls.last.method, 'moveTo');
      },
    );
  });
}
