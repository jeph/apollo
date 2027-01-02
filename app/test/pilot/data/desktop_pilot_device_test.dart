import 'dart:async';

import 'package:apollo/pilot/data/desktop_pilot_device.dart';
import 'package:apollo/pilot/domain/pilot_device.dart';
import 'package:apollo/pilot/domain/screen_share.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/desktop_fakes.dart';
import 'fake_pilot_line.dart';

void main() {
  group('DesktopPilotDevice', () {
    late List<String> steps;
    late List<PilotEvent> events;
    late FakeScreenShare share;
    late List<FakePilotLine> lines;
    late Completer<void> opening;
    late DesktopPilotDevice device;

    setUp(() {
      steps = [];
      events = [];
      lines = [];
      opening = Completer()..complete();
      share = FakeScreenShare(steps);
      device = DesktopPilotDevice(
        displays: FakeDisplays()
          ..mouse = (display: 'monitor', point: (x: 1, y: 1)),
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
      expect(whileAsked, ['share monitor']);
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

      await device.close();

      expect(steps.sublist(2), ['line closed', 'share stopped']);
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

      expect(steps, ['share monitor', 'share stopped']);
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
