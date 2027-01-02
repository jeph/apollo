@TestOn('mac-os || windows')
library;

import 'dart:async';
import 'dart:convert';

import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:apollo/pilot/data/desktop_pilot_device.dart';
import 'package:apollo/pilot/data/ink_window.dart';
import 'package:apollo/pilot/domain/computer_apps.dart';
import 'package:apollo/pilot/domain/computer_hands.dart';
import 'package:apollo/pilot/domain/pilot_device.dart';
import 'package:apollo/pilot/domain/pilot_limits.dart';
import 'package:apollo/pilot/domain/pilot_screen.dart';
import 'package:apollo/pilot/domain/screen_reader.dart';
import 'package:apollo/pilot/domain/screen_share.dart';
import 'package:apollo/pilot/domain/user_activity.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/desktop_fakes.dart';
import 'fake_pilot_line.dart';

final class _Computer(final List<String> _steps)
    extends Fake
    implements
        ComputerHands,
        ComputerApps,
        ScreenReader,
        PilotScreen,
        UserActivity,
        PilotLimits {
  final user = StreamController<UserAction>.broadcast(sync: true);
  bool isAllowed = true;
  void Function()? onStop;

  @override
  Stream<UserAction> get actions => user.stream;

  @override
  Stream<PilotFreedom> get freedom => Stream.value(PilotFreedom.use);

  @override
  Future<bool> get areAllowed async => isAllowed;

  @override
  Future<void> askForPermission() async => _steps.add('ask for control');

  @override
  Future<void> releaseAll() async => _steps.add('release all');

  @override
  Future<bool> showBanner(
    String display, {
    required void Function() onStop,
  }) async {
    _steps.add('banner on $display');
    this.onStop = onStop;
    return true;
  }

  @override
  Future<void> close() async => _steps.add('banner closed');
}

Display _monitor({
  double width = 2500,
  double height = 1400,
  double scale = 1,
}) => Display(
  id: 'monitor',
  left: 0,
  top: 0,
  width: width,
  height: height,
  free: (left: 0, top: 0, right: width, bottom: height),
  scale: scale,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DesktopPilotDevice', () {
    late List<String> steps;
    late List<PilotEvent> events;
    late FakeScreenShare share;
    late List<FakePilotLine> lines;
    late Completer<void> opening;
    late _Computer computer;
    late FakeFloatingWindows windows;
    late FakeComputer state;
    late FakeDisplays displays;
    late DesktopPilotDevice device;

    setUp(() {
      steps = [];
      events = [];
      lines = [];
      opening = Completer()..complete();
      share = FakeScreenShare(steps);
      computer = _Computer(steps);
      windows = FakeFloatingWindows();
      state = FakeComputer();
      displays = FakeDisplays()
        ..mouse = (display: 'monitor', point: (x: 1, y: 1));
      device = DesktopPilotDevice(
        parts: (
          hands: computer,
          apps: computer,
          reader: computer,
          screen: computer,
          ink: InkWindow(windows),
        ),
        computer: state,
        activity: computer,
        limits: computer,
        hideSheet: () async => steps.add('sheet hidden'),
        now: () => .zero,
        startTimer: Timer.new,
        displays: displays,
        share: share,
        openLine: (screen, picture) async {
          steps.add('line with $screen');
          await opening.future;
          final line = FakePilotLine(steps);
          lines.add(line);
          return line;
        },
        newId: () => 'an-id',
      )..events.listen(events.add);
    });

    final isUnavailable = throwsA(PilotDeviceFailure.unavailable);

    test('should only connect once it may share the screen', () async {
      final answer = Completer<String>();
      share.onStart = () => answer.future;
      final offer = device.open();
      await pumpEventQueue();
      final whileAsked = [...steps];

      answer.complete('the track');

      // The largest picture of the display that Skydive takes.
      expect(await offer, (sdp: 'the offer', width: 2720, height: 1530));
      expect(whileAsked, ['sheet hidden', 'share monitor']);
      expect(steps.last, 'line with the track');
      expect(events, const [PilotShared()]);
    });

    for (final (failure, event) in const [
      (ScreenShareFailure.refused, PilotRefused()),
      (ScreenShareFailure.stopped, PilotUnshared()),
      (ScreenShareFailure.failed, PilotClosed()),
    ]) {
      test('should report when the screen is ${failure.name} at the '
          'start', () async {
        share.onStart = () async => throw failure;

        await expectLater(device.open(), isUnavailable);

        expect(events, [event]);
        expect(lines, isEmpty);
      });

      test('should report when the screen is ${failure.name} in a '
          'call', () async {
        await device.open();

        share.ended.add(failure);

        expect(events.last, event);
      });
    }

    test('should pass on what the line tells', () async {
      await device.open();

      lines.single.reports.add(const PilotConnected());
      lines.single.levels.add(0.5);

      expect(events, const [PilotShared(), PilotConnected(), PilotLevel(0.5)]);
    });

    test('should ask for the mouse and the keyboard first', () async {
      computer.isAllowed = false;

      await expectLater(device.open(), throwsA(PilotDeviceFailure.controlOff));

      expect(steps, ['ask for control']);
    });

    Future<void> connect() async {
      await device.open();
      lines.single.reports.add(const PilotConnected());
      await pumpEventQueue();
    }

    void order(String command) => lines.single.reports.add(
      PilotMessage(
        jsonEncode({
          'type': 'computer.commands',
          'updates': [
            {
              'op': 'ready',
              'command_id': '1',
              'command': {'type': command},
            },
          ],
        }),
      ),
    );

    test('should only let Skydive work where its ink shows', () async {
      await connect();

      expect(windows.opened.single.setup.center.display, 'monitor');
      expect(windows.opened.single.isShown, isTrue);
      order('hangup');
      await pumpEventQueue();
      expect(events.last, const PilotStopped());
    });

    test('should end when the user stops it in the banner', () async {
      await connect();

      expect(steps.last, 'banner on monitor');
      computer.onStop!();

      expect(events.last, const PilotStopped());
    });

    test('should end when the ink has no window', () async {
      windows.failure = FloatingWindowFailure.failed;

      await connect();

      expect(events.last, const PilotClosed());
    });

    test('should pass on what Skydive does not do itself', () async {
      await connect();

      lines.single.reports.add(
        const PilotMessage('{"type":"session.created"}'),
      );

      expect(events.last, const PilotMessage('{"type":"session.created"}'));
    });

    test('should end when it can not notice the user', () async {
      await connect();

      computer.user.addError(UserActivityFailure.notAllowed);
      expect(events.last, const PilotControlLost());

      computer.user.addError(UserActivityFailure.failed);
      expect(events.last, const PilotClosed());
    });

    for (final (name, away) in [
      ('locks the computer', (isLocked: true, isScreenOff: false)),
      ('turns the screen off', (isLocked: false, isScreenOff: true)),
    ]) {
      final left = (
        savesPower: false,
        reducesMotion: false,
        isLocked: away.isLocked,
        isScreenOff: away.isScreenOff,
      );

      test('should end when the user $name', () async {
        await connect();

        state.change(left);

        expect(events.last, const PilotStopped());
      });

      test('should end when the user $name while it opens', () async {
        final answer = Completer<String>();
        share.onStart = () => answer.future;
        final offer = device.open();
        await pumpEventQueue();
        state.change(left);
        answer.complete('the track');
        await offer;

        expect(events, const [PilotShared(), PilotStopped()]);
      });
    }

    for (final (name, change) in [
      ('has another size', _monitor(width: 1400, height: 2500)),
      ('has another scale', _monitor(scale: 2)),
      ('is gone', null),
    ]) {
      final changed = DisplayLayout([FakeDisplays().current.main, ?change]);

      test('should end when its display $name', () async {
        await connect();

        displays.change(changed);

        expect(events.last, const PilotDisplayChanged());
      });

      test('should end when its display $name while it opens', () async {
        final answer = Completer<String>();
        share.onStart = () => answer.future;
        final offer = device.open();
        await pumpEventQueue();
        displays.change(changed);
        answer.complete('the track');
        await offer;

        expect(events, const [PilotShared(), PilotDisplayChanged()]);
      });
    }

    test('should go on when only the bars of its display change', () async {
      await connect();

      displays.change(DisplayLayout([_monitor()]));

      expect(events, isNot(contains(const PilotDisplayChanged())));
    });

    test('should let the last call end before the next one starts', () async {
      await connect();
      final closing = lines.single.closing = Completer<void>();
      final closed = device.close();
      steps.clear();

      final offer = device.open();
      await pumpEventQueue();
      expect(steps, isEmpty);
      closing.complete();
      await closed;
      await offer;

      expect(steps, [
        'line closed',
        'share stopped',
        'sheet hidden',
        'share monitor',
        'line with the track',
      ]);
    });

    test('should leave nothing on the screen', () async {
      await connect();

      await device.close();

      expect(windows.opened.single.isClosed, isTrue);
      expect(device.pilot.value, isNull);
      expect(computer.user.hasListener, isFalse);
    });

    test('should let Skydive forget what it heard when muted', () async {
      await device.open();

      await device.setMuted(muted: true);
      final whileMuted = lines.single.isMicrophoneOn;
      await device.setMuted(muted: false);

      expect((whileMuted, lines.single.isMicrophoneOn), (false, true));
      expect(lines.single.sent, [
        {'type': 'audio_clear', 'event_id': 'an-id'},
      ]);
    });

    test('should close the line before the pictures end', () async {
      await device.open();

      steps.clear();
      await device.close();

      expect(
        steps,
        unorderedEquals([
          'release all',
          'banner closed',
          'line closed',
          'share stopped',
        ]),
      );
      expect(
        steps.indexOf('line closed'),
        lessThan(steps.indexOf('share stopped')),
      );
      await expectLater(device.send('{}'), isUnavailable);
    });

    test('should share nothing when closed while the user is asked', () async {
      final answer = Completer<String>();
      share.onStart = () => answer.future;
      final offer = expectLater(device.open(), isUnavailable);
      await pumpEventQueue();

      await device.close();
      answer.complete('the track');
      await offer;

      expect(steps, ['sheet hidden', 'share monitor', 'share stopped']);
      expect(events, isEmpty);
    });

    test('should leave no line when closed while it opens', () async {
      opening = Completer();
      final offer = expectLater(device.open(), isUnavailable);
      await pumpEventQueue();

      await device.close();
      opening.complete();
      await offer;

      expect(steps.last, 'line closed');
      await expectLater(device.send('{}'), isUnavailable);
    });
  });
}
