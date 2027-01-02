@TestOn('mac-os || windows')
library;

import 'dart:async';

import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/assistant/data/desktop_pip.dart';
import 'package:apollo/assistant/data/desktop_sheet.dart';
import 'package:apollo/assistant/data/pip.dart';
import 'package:apollo/assistant/data/pip_place_store.dart';
import 'package:apollo/assistant/domain/assistant_bubble.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/pip_hat.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/shared/drawing/drawing_shaders.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/assistant_fakes.dart';
import '../../support/desktop_fakes.dart';

AssistantFrame _frame({bool hasChat = false, BubbleLook? live}) => (
  mood: AssistantMood.resting,
  appearance: AppearanceMode.auto,
  reachesBottomEdge: false,
  title: hasChat ? 'Dinner' : null,
  keepsBubble: true,
  seat: null,
  live: live,
  isChatOn: false,
  approval: null,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DesktopPip', () {
    late FakeFloatingWindows windows;
    late FakeDisplays displays;
    late MemoryAssistantBubbleRepository bubble;
    late DesktopSheet sheet;
    late FakeComputer computer;
    late List<String> compiled;
    late Completer<void> compiling;
    late DesktopPip pip;
    final call = const LiveOngoing().bubble;

    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      windows = FakeFloatingWindows();
      displays = FakeDisplays();
      bubble = MemoryAssistantBubbleRepository();
      computer = FakeComputer();
      sheet = DesktopSheet(windows: windows, displays: displays);
      compiled = [];
      compiling = Completer()..complete();
      pip = DesktopPip(
        windows: windows,
        displays: displays,
        bubble: bubble,
        sheet: sheet,
        place: PipPlaceStore(SharedPreferencesAsync()),
        computer: computer,
        shaders: DrawingShaders(
          compile: (names, {required inPictures}) async {
            compiled.addAll(names);
            await compiling.future;
          },
        ),
        agentName: () => 'Hermes',
        sheetPixelRatio: () => 2,
      )..turn(on: true);
    });

    List<FakeFloatingWindow> shown() => [
      for (final window in windows.opened)
        if (window.setup.window == AppWindow.pip && window.isShown) window,
    ];

    /// Loading a shader is real work, and he takes half a second to go.
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 800));

    /// Pointers only work in a widget test, and [settle] needs real time.
    void testPointer(String description, Future<void> Function() test) =>
        testWidgets(description, (tester) async => await tester.runAsync(test));

    test('should only come for a chat, and go with it', () async {
      await settle();
      expect(shown(), isEmpty);

      pip.render(_frame(hasChat: true));
      await settle();
      expect(shown(), hasLength(1));

      pip.render(_frame());
      await settle();
      expect(shown(), isEmpty);
      expect(windows.opened.single.isClosed, isTrue);
    });

    test('should stay without a chat if the user wants him to', () async {
      bubble.change(() => bubble.alwaysShown = true);
      await settle();

      expect(shown(), hasLength(1));
    });

    test('should go when the assistant is turned off', () async {
      bubble.change(() => bubble.alwaysShown = true);
      await settle();

      await sheet.dismiss();
      pip.turn(on: false);
      await settle();
      expect(shown(), isEmpty);

      pip.turn(on: true);
      await settle();
      expect(shown(), hasLength(1));
    });

    test(
      'should go down with a sheet that leaves nothing to stay for',
      () async {
        await settle();
        unawaited(sheet.open(resume: false));
        await pumpEventQueue();
        await pip.handover.enter();
        pip.render(_frame(hasChat: true));
        await settle();
        expect(pip.handover.shownIn.value, AppWindow.sheet);
        expect(shown(), isEmpty);

        pip.render(_frame());
        final closing = sheet.close();
        await pumpEventQueue();
        expect(pip.handover.shownIn.value, AppWindow.sheet);
        sheet.left();
        await closing;
        await pumpEventQueue();

        expect(pip.handover.shownIn.value, AppWindow.pip);
        expect(shown(), isEmpty);
      },
    );

    test('should wait at the edge until the sheet takes him', () async {
      pip.render(_frame(hasChat: true));
      await settle();
      await sheet.open(resume: false);

      pip.render(_frame());
      await settle();
      expect(shown(), hasLength(1));

      await sheet.dismiss();
      await settle();
      expect(shown(), isEmpty);
    });

    test('should be at the right edge of the main display', () async {
      pip.render(_frame(hasChat: true));
      await settle();

      final DisplayPlace(:display, :point) = shown().single.center;
      expect(display, 'laptop');
      expect(point.x, 1473);
      expect(point.y, 639);
    });

    test('should stay away once dismissed, except for a call', () async {
      pip.render(_frame(hasChat: true));
      await settle();

      await sheet.dismiss();
      await settle();
      expect(shown(), isEmpty);

      pip.render(_frame(hasChat: true, live: call));
      await settle();
      expect(shown(), hasLength(1));
    });

    test(
      'should put on another hat when the sheet opens, if he is away',
      () async {
        bubble
          ..hat = PipHat.fez
          ..hatRotation = (
            every: Duration.zero,
            leftOut: {...PipHat.values}
              ..removeAll([PipHat.none, PipHat.fez, PipHat.crown]),
          );
        await settle();
        expect(bubble.hat, PipHat.fez);

        await sheet.open(resume: true);
        await settle();

        expect(bubble.hat, PipHat.crown);
        expect(bubble.hatChanged, isNotNull);
        expect(pip.figure.hat, PipHat.crown);
        expect(compiled, containsAll(Pip.shadersOf(PipHat.crown)));
      },
    );

    test('should only put on a hat that is ready, if the user takes the next '
        'one away meanwhile', () async {
      bubble
        ..hat = PipHat.fez
        ..hatRotation = (
          every: Duration.zero,
          leftOut: {...PipHat.values}
            ..removeAll([PipHat.fez, PipHat.crown, PipHat.wizard]),
        );
      await settle();
      compiling = Completer();
      pip.render(_frame());
      await sheet.open(resume: true);
      await settle();
      final next = PipHat.values.byName(compiled.last.split('_')[1]);

      bubble.change(
        () => bubble.hatRotation = (
          every: Duration.zero,
          leftOut: {...bubble.hatRotation.leftOut, next},
        ),
      );
      await settle();
      compiling.complete();
      await settle();

      expect(bubble.hat, isNot(anyOf(PipHat.fez, next)));
      expect(compiled, containsAll(Pip.shadersOf(pip.figure.hat)));
    });

    for (final (frame, waiting, description) in [
      (_frame(), BubbleNews.none, 'Hermes'),
      (_frame(hasChat: true), BubbleNews.none, 'Dinner'),
      (_frame(hasChat: true), BubbleNews.something, 'Hermes, something new'),
      (_frame(), BubbleNews.question, 'Hermes, needs your answer'),
      (_frame(live: call), BubbleNews.none, 'Hermes Live'),
    ]) {
      test('should be "$description" to a screen reader', () async {
        bubble.change(() => bubble.waiting = waiting);
        pip.render(frame);
        await settle();

        expect(pip.description.value, description);
      });
    }

    test('should stay after a call that was hung up beside him', () async {
      pip.render(_frame(live: call));
      await settle();

      sheet.tell(const BubbleTouched(BubbleGesture.hangUp));
      pip.render(_frame());
      await settle();
      expect(shown(), hasLength(1));

      await sheet.dismiss();
      await settle();
      expect(shown(), isEmpty);
    });

    test('should wait for the shaders of his hat', () async {
      compiling = Completer();
      bubble.hat = PipHat.crown;
      pip.render(_frame(hasChat: true));
      await settle();
      expect(shown(), isEmpty);

      compiling.complete();
      await settle();

      expect(compiled, containsAll(Pip.shadersOf(PipHat.crown)));
      expect(shown(), hasLength(1));
    });

    group('on the X', () {
      late List<AssistantEvent> events;

      setUp(() {
        events = [];
        sheet.events.listen(events.add);
      });

      /// He takes a tenth of a second to be held, and is gone at once.
      Future<void> drop() async {
        computer.change((
          savesPower: false,
          reducesMotion: true,
          isLocked: false,
          isScreenOff: false,
        ));
        const at = Offset(90, 90);
        pip
          ..onPointer(const PointerDownEvent(position: at))
          ..onPointer(PointerMoveEvent(position: at + const Offset(-715, 175)));
        final binding = SchedulerBinding.instance;
        for (var i = 0; i < 20; i++) {
          binding
            ..handleBeginFrame(Duration(milliseconds: 16 * i))
            ..handleDrawFrame();
        }
        pip.onPointer(PointerUpEvent(position: at + const Offset(-715, 175)));
        await settle();
      }

      testPointer('should be dismissed', () async {
        pip.render(_frame(hasChat: true));
        await settle();

        await drop();

        expect(shown(), isEmpty);
        expect(events, [isA<AssistantDismissed>()]);
      });

      testPointer(
        'should not come back while the sheet still slides',
        () async {
          bubble.change(() => bubble.alwaysShown = true);
          await sheet.open(resume: true);
          await settle();
          await drop();

          bubble.change(() {});
          await settle();
          expect(shown(), isEmpty);
        },
      );

      testPointer('should hang up first and stay away afterwards', () async {
        pip.render(_frame(hasChat: true, live: call));
        await settle();

        await drop();
        expect(shown(), isEmpty);
        expect(events, [const BubbleTouched(.drop)]);

        pip.render(_frame(hasChat: true, live: call));
        await settle();
        expect(shown(), isEmpty);

        pip.render(_frame(hasChat: true));
        await settle();
        expect(shown(), isEmpty);
        expect(events.last, isA<AssistantDismissed>());
      });
    });

    testPointer('should leave a click during a call to the buttons', () async {
      var clicks = 0;
      pip
        ..onCallTap = (() => clicks++)
        ..render(_frame(hasChat: true, live: call));
      await settle();

      pip
        ..onPointer(const PointerDownEvent(position: Offset(90, 90)))
        ..onPointer(const PointerUpEvent(position: Offset(90, 90)));
      await settle();

      expect(clicks, 1);
      expect(
        windows.opened.map((window) => window.setup.window),
        isNot(contains(AppWindow.sheet)),
      );
    });

    test('should not be drawn while nobody can see him', () async {
      await settle();
      computer.change((
        savesPower: false,
        reducesMotion: false,
        isLocked: true,
        isScreenOff: false,
      ));
      expect(pip.handover.shownIn.value, isNull);

      computer.change((
        savesPower: true,
        reducesMotion: false,
        isLocked: false,
        isScreenOff: false,
      ));
      expect(pip.handover.shownIn.value, AppWindow.pip);
    });
  });
}
