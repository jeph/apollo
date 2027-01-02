@TestOn('mac-os || windows')
library;

import 'dart:async';
import 'dart:convert';

import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/pilot/data/computer_pilot.dart';
import 'package:apollo/pilot/data/ink_window.dart';
import 'package:apollo/pilot/domain/computer_apps.dart';
import 'package:apollo/pilot/domain/computer_hands.dart';
import 'package:apollo/pilot/domain/pilot_device.dart';
import 'package:apollo/pilot/domain/pilot_screen.dart';
import 'package:apollo/pilot/domain/screen_reader.dart';
import 'package:apollo/pilot/domain/user_activity.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../live/domain/fake_timers.dart';
import '../../support/desktop_fakes.dart';

const _mail = ComputerApp(id: '/Mail.app', names: ['E-Mail', 'Mail']);

final class _Computer
    implements
        ComputerHands,
        ComputerApps,
        ScreenReader,
        PilotScreen,
        ComputerPilotListener {
  /// What was done to the computer.
  final done = <Object>[];
  final sent = <Map<String, Object?>>[];
  final told = <PilotEvent>[];
  PilotQuestion? question;
  String consequence = '';
  Completer<bool> agreement = Completer();

  /// Null if it is there at once.
  Completer<bool>? banner;
  QuestionView view = .whole;
  late void Function() stop;
  HandsFailure? failure;

  @override
  Future<bool> get areAllowed async => true;

  @override
  Future<void> askForPermission() async {}

  @override
  Future<void> moveTo(DisplayPlace place) => _do(place);

  @override
  Future<void> pressButton(MouseButton button, {int clickCount = 1}) =>
      _do('${button.name} down');

  @override
  Future<void> releaseButton(MouseButton button, {int clickCount = 1}) =>
      _do('${button.name} up');

  @override
  Future<void> scroll({double right = 0, double down = 0}) =>
      _do((right, down));

  @override
  Future<void> pressKey(ComputerKey key) => _do(key);

  @override
  Future<void> releaseKey(ComputerKey key) async {}

  @override
  Future<void> useShortcut(SystemShortcut shortcut) => _do(shortcut);

  @override
  Future<void> type(String text) => _do(text);

  @override
  Future<void> releaseAll() async => done.add('release all');

  Future<void> _do(Object what) async {
    done.add(what);
    if (failure case final failure?) throw failure;
  }

  @override
  Future<List<ComputerApp>> installed() async => const [_mail];

  @override
  Future<void> open(ComputerApp app) => _do(app);

  @override
  Future<void> openLink(String link) async => throw AppsFailure.notFound;

  @override
  Future<ScreenText> read(String display) async => (
    frontApp: display,
    lines: const [ScreenLine('Milk', (left: 0, top: 0, right: 1, bottom: 1))],
  );

  @override
  Future<bool> showBanner(
    String display, {
    required void Function() onStop,
  }) async {
    stop = onStop;
    return await banner?.future ?? true;
  }

  @override
  Future<QuestionView> showQuestion(PilotQuestion question) async {
    this.question = question;
    return view;
  }

  @override
  Future<bool> awaitAnswer() => agreement.future;

  @override
  void sayOnQuestion(String text) => consequence = text;

  @override
  Future<void> cancelConfirm() async {
    question = null;
    done.add('question gone');
  }

  @override
  Future<void> close() async => done.add('screen closed');

  @override
  void castMagic() {}

  @override
  void send(String message) =>
      sent.add(jsonDecode(message) as Map<String, Object?>);

  @override
  void sendPicture() {}

  @override
  void tell(PilotEvent event) => told.add(event);
}

void main() {
  group('ComputerPilot', () {
    late _Computer computer;
    late FakeTimers timers;
    late Duration now;
    late ComputerPilot pilot;

    ComputerPilot make() => ComputerPilot(
      picture: (width: 1000, height: 500),
      display: const Display(
        id: 'laptop',
        left: 0,
        top: 0,
        width: 2000,
        height: 1000,
        free: (left: 0, top: 0, right: 2000, bottom: 1000),
      ),
      parts: (
        hands: computer,
        apps: computer,
        reader: computer,
        screen: computer,
        ink: InkWindow(FakeFloatingWindows()),
      ),
      listener: computer,
      now: () => now,
      startTimer: timers.start,
    )..allow(.use);

    setUp(() async {
      computer = _Computer();
      timers = FakeTimers();
      now = const Duration(hours: 5);
      pilot = make();
      addTearDown(pilot.close);
      await pilot.start();
    });

    Future<void> pass(Duration time) async {
      now += time;
      timers.elapse(time);
      await pumpEventQueue();
    }

    Future<void> order(List<Map<String, Object?>> commands) {
      pilot.receive(
        jsonEncode({
          'type': 'computer.commands',
          'updates': [
            for (final (index, command) in commands.indexed)
              {'op': 'ready', 'command_id': '$index', 'command': command},
          ],
        }),
      );
      return pumpEventQueue();
    }

    Future<String> use(String tool, String argument) async {
      pilot.receive(
        jsonEncode({
          'type': 'tool.call',
          'call_id': '7',
          'name': tool,
          'arguments': {'any': argument},
        }),
      );
      await pumpEventQueue();
      return computer.sent.last['output']! as String;
    }

    List<Object?> statuses() => [
      for (final message in computer.sent)
        if (message['results'] case final List<Object?> results)
          for (final result in results)
            (result! as Map)['code'] ?? (result as Map)['status'],
    ];

    test('should click, pause and type one after another', () async {
      await order([
        {'type': 'move', 'x': 100, 'y': 50},
        {'type': 'click'},
        {'type': 'sleep', 'ms': 300},
        {'type': 'text', 'text': 'Grüße 🎩'},
      ]);
      await pass(const Duration(milliseconds: 299));
      final before = [...computer.done];
      await pass(const Duration(milliseconds: 1));

      expect(before, [
        (display: 'laptop', point: (x: 201.0, y: 101.0)),
        'left down',
        'left up',
      ]);
      expect(computer.done.skip(before.length), ['Grüße 🎩']);
      expect(statuses(), List.filled(4, 'succeeded'));
      expect(computer.told, [const PilotActed()]);
    });

    test('should find every key and shortcut of Kotlin in Dart', () async {
      const keys =
          'alt ctrl cmd shift fn backspace delete down end enter escape home '
          'left pagedown pageup right space tab up f1 f2 f3 f4 f5 f6 f7 f8 f9 '
          'f10 f11 f12';
      const shortcuts =
          'spotlight mission_control show_desktop space_left space_right';
      await order([
        for (final key in keys.split(' ')) {'type': 'press', 'key': key},
        for (final name in shortcuts.split(' '))
          {'type': 'hotkey', 'name': name},
        {'type': 'press', 'character': 'ß'},
      ]);

      expect(computer.done, [
        ...SpecialKey.values,
        ...SystemShortcut.values,
        const CharacterKey('ß'),
      ]);
    });

    test('should tell Skydive why a click failed', () async {
      computer.failure = HandsFailure.blocked;
      await order([
        {'type': 'click'},
      ]);

      expect(computer.done.last, 'release all');
      expect(statuses().single, isNot('succeeded'));
    });

    test('should take a question back when the user takes over', () async {
      await order([
        {
          'type': 'confirm',
          'at': [100, 50],
          'title': 'Send',
          'ms': 5000,
        },
        {'type': 'click'},
      ]);
      expect(computer.question, (title: 'Send', isAtTop: false));
      expect(computer.consequence, 'Pilot goes on in 5 seconds.');

      pilot.userActed(.button);
      await pumpEventQueue();

      expect(computer.question, isNull);
      expect(computer.done, isNot(contains('left down')));
      expect(computer.done, contains('release all'));
    });

    test('should let go when the user takes over between orders', () async {
      await order([
        {'type': 'hold', 'key': 'cmd'},
      ]);
      pilot.userActed(.button);
      await pumpEventQueue();

      expect(computer.done, [SpecialKey.meta, 'release all']);
      expect(computer.sent.last['text'], contains('what you held was let go'));
    });

    test('should know everything that the user can do', () async {
      for (final input in UserInput.values) {
        pilot
          ..userActed(input)
          ..userActed(.release);
        computer.done.clear();
        await order([
          {'type': 'press', 'key': 'a'},
        ]);

        expect(computer.done, isNotEmpty, reason: input.name);
      }
    });

    test('should click only once the question is gone', () async {
      await order([
        {
          'type': 'confirm',
          'at': [100, 400],
          'title': 'Send',
        },
      ]);
      expect(computer.question!.isAtTop, isTrue);
      computer.agreement.complete(true);
      await pumpEventQueue();

      expect(
        computer.done.indexOf('question gone'),
        lessThan(computer.done.indexOf('left down')),
      );
    });

    test('should not click when the question is cut off', () async {
      computer.view = .cutOff;
      await order([
        {
          'type': 'confirm',
          'at': [100, 50],
          'ms': 5000,
        },
      ]);
      for (var second = 0; second < 5; second++) {
        await pass(const Duration(seconds: 1));
      }

      expect(computer.question, isNull);
      expect(computer.done, isNot(contains('left down')));
    });

    test('should end when the user stops it', () {
      computer.stop();
      expect(computer.told, [const PilotStopped()]);
    });

    test('should do nothing before the user can stop it', () async {
      const openMail =
          '{"type":"tool.call","call_id":"7","name":"open_app",'
          '"arguments":{"any":"mail"}}';
      computer.banner = Completer();
      pilot = make();
      addTearDown(pilot.close);
      final starting = pilot.start();
      pilot.receive(openMail);
      await pumpEventQueue();
      expect(computer.done, isEmpty);

      computer.banner!.complete(true);
      await starting;
      await pumpEventQueue();
      expect(computer.done, [_mail]);
    });

    test('should keep the time of what came before the banner', () async {
      computer.banner = Completer();
      pilot = make();
      addTearDown(pilot.close);
      final starting = pilot.start();
      pilot.clockShowed(const Duration(seconds: 100));
      await pass(const Duration(seconds: 1));
      pilot.userActed(.scroll);
      await pass(const Duration(seconds: 1));
      computer.banner!.complete(true);
      await starting;
      const unixSince1900 = Duration(days: 25567);
      const seenAt = Duration(milliseconds: 100500);
      pilot.receive(
        jsonEncode({
          'type': 'computer.commands',
          'updates': [
            {
              'op': 'ready',
              'command_id': '0',
              'command': {'type': 'click'},
              'input_video_capture_ntp_ms':
                  (unixSince1900 + seenAt).inMilliseconds,
            },
          ],
        }),
      );
      await pumpEventQueue();

      expect(statuses(), ['stale_input']);
    });

    test('should never do anything if the user could not stop it', () async {
      computer.banner = Completer()..complete(false);
      pilot = make();
      addTearDown(pilot.close);
      await pilot.start();
      await order([
        {'type': 'text', 'text': 'Hi'},
      ]);
      pilot.userActed(.button);
      await order([
        {'type': 'text', 'text': 'Hi'},
      ]);
      await pass(const Duration(seconds: 1));

      expect(computer.told, [const PilotClosed()]);
      expect(computer.done, isEmpty);
      expect(computer.sent, isEmpty);
    });

    test('should open apps and read the screen', () async {
      expect(await use('open_app', 'mail'), 'E-Mail is opening.');
      expect(computer.done, [_mail]);
      expect(await use('read_screen', ''), 'laptop\nMilk');
      expect(
        await use('open_link', 'tel:+123'),
        'No app on this device opens such links.',
      );
    });

    test('should let go of everything and fall silent when closed', () async {
      await order([
        {'type': 'hold', 'key': 'cmd'},
        {
          'type': 'confirm',
          'at': [100, 50],
        },
      ]);
      await pilot.close();
      computer.sent.clear();
      pilot
        ..userActed(.button)
        ..receive('late');
      await pass(const Duration(minutes: 1));

      expect(computer.done, contains('release all'));
      expect(computer.done.last, 'screen closed');
      expect(computer.sent, isEmpty);
    });

    test('should draw ink in the pixels of the display', () async {
      var changes = 0;
      pilot.inkChanges.addListener(() => changes++);
      await order([
        {
          'type': 'ink',
          'tool': 'pen',
          'gesture': 'stroke',
          'color': 'blue',
          'points': [
            [10, 10],
            [40, 10],
          ],
        },
        {
          'type': 'ink',
          'tool': 'text',
          'text': 'Here',
          'points': [
            [10, 50],
          ],
        },
      ]);
      pilot.drawInk(2);
      pilot.ink.play();
      final image = await pilot.ink.picture.value!.toImage(200, 300);
      final pixels = (await image.toByteData())!;
      image.dispose();
      int rgba(int x, int y) => pixels.getUint32((y * 200 + x) * 4);

      expect(changes, 1);
      expect(computer.told, contains(const PilotSaid('Here')));
      expect(rgba(100, 40) & 0xFF, 0xFF);
      expect(rgba(100, 100), 0);
      expect(rgba(60, 210) & 0xFF, 0xFF);
    });
  });
}
