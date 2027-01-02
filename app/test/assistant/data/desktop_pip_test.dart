@TestOn('mac-os || windows')
library;

import 'dart:async';

import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/assistant/data/desktop_pip.dart';
import 'package:apollo/assistant/data/desktop_sheet.dart';
import 'package:apollo/assistant/data/pip.dart';
import 'package:apollo/assistant/data/pip_place_store.dart';
import 'package:apollo/assistant/data/shared_preferences_assistant_bubble.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/pip_hat.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/shared/drawing/drawing_shaders.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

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

final class _Preferences() extends InMemorySharedPreferencesAsync {
  this : super.empty();

  bool isBroken = false;

  @override
  Future<Map<String, Object>> getPreferences(
    GetPreferencesParameters parameters,
    SharedPreferencesOptions options,
  ) => isBroken
      ? throw PlatformException(code: 'broken')
      : super.getPreferences(parameters, options);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DesktopPip', () {
    late FakeFloatingWindows windows;
    late FakeDisplays displays;
    late SharedPreferencesAssistantBubble bubble;
    late SharedPreferencesAsync stored;
    late _Preferences preferences;
    late DesktopSheet sheet;
    late FakeComputer computer;
    late List<String> compiled;
    late Completer<void> compiling;
    late DesktopPip pip;
    final call = const LiveOngoing().bubble;

    setUp(() {
      preferences = _Preferences();
      SharedPreferencesAsyncPlatform.instance = preferences;
      windows = FakeFloatingWindows();
      displays = FakeDisplays();
      bubble = SharedPreferencesAssistantBubble();
      stored = SharedPreferencesAsync();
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

    /// What Apollo stores tells him that something is new.
    Future<void> store(String key, Object value) async {
      await (value is bool
          ? stored.setBool(key, value)
          : stored.setString(key, '$value'));
      await bubble.setPipHat(PipHat.none);
    }

    Future<void> keep() async {
      await store('paired', true);
      await bubble.setAlwaysShown(shown: true);
    }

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
      await keep();
      await settle();

      expect(shown(), hasLength(1));
    });

    test('should go when the assistant is turned off', () async {
      await keep();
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

    /// He wears a fez and changes it whenever the sheet opens.
    Future<void> allow(Set<PipHat> hats) async {
      await bubble.setPipHat(PipHat.fez);
      await bubble.setPipHatRotation((
        every: Duration.zero,
        leftOut: {...PipHat.values}..removeAll(hats),
      ));
    }

    test('should keep his hat when the shortcut ends a call', () async {
      await allow({PipHat.fez, PipHat.crown});
      await settle();
      await sheet.open(resume: true);
      await settle();
      expect(await bubble.pipHat(), PipHat.crown);
      pip.render(_frame(hasChat: true, live: call));

      await sheet.toggle();
      pip.render(_frame(hasChat: true));
      await settle();

      expect(sheet.isOpen, isTrue);
      expect(await bubble.pipHat(), PipHat.crown);
    });

    test(
      'should put on another hat when the sheet opens, if he is away',
      () async {
        await allow({PipHat.none, PipHat.fez, PipHat.crown});
        await settle();
        expect(await bubble.pipHat(), PipHat.fez);

        await sheet.open(resume: true);
        await settle();

        expect(await bubble.pipHat(), PipHat.crown);
        expect(await stored.getInt('pip.hat.changed'), isNotNull);
        expect(pip.figure.hat, PipHat.crown);
        expect(compiled, containsAll(Pip.shadersOf(PipHat.crown)));
      },
    );

    test('should only put on a hat that is ready, if the user takes the next '
        'one away meanwhile', () async {
      await allow({PipHat.fez, PipHat.crown, PipHat.wizard});
      await settle();
      compiling = Completer();
      pip.render(_frame());
      await sheet.open(resume: true);
      await settle();
      final next = PipHat.values.byName(compiled.last.split('_')[1]);

      await allow({PipHat.fez, PipHat.crown, PipHat.wizard}..remove(next));
      await settle();
      compiling.complete();
      await settle();

      expect(await bubble.pipHat(), isNot(anyOf(PipHat.fez, next)));
      expect(compiled, containsAll(Pip.shadersOf(pip.figure.hat)));
    });

    for (final (frame, waiting, description) in [
      (_frame(), <String, String>{}, 'Hermes'),
      (_frame(hasChat: true), {'view': 'chat:dinner'}, 'Dinner'),
      (_frame(hasChat: true), {'view': 'chats'}, 'Hermes'),
      (_frame(hasChat: true), {'news.trip': '1:0'}, 'Hermes, something new'),
      (
        _frame(),
        {'last': 'dinner', 'question': 'dinner'},
        'Hermes, needs your answer',
      ),
      (_frame(live: call), <String, String>{}, 'Hermes Live'),
    ]) {
      test(
        'should be "$description" to a screen reader with $waiting',
        () async {
          for (final MapEntry(:key, :value) in waiting.entries) {
            await store(key, value);
          }
          pip.render(frame);
          await settle();

          expect(pip.description.value, description);
        },
      );
    }

    group('opening the sheet', () {
      late List<AssistantOpened> openings;

      setUp(() {
        openings = [];
        sheet.events.listen((event) {
          if (event is AssistantOpened) openings.add(event);
          if (event is AssistantClosed) scheduleMicrotask(sheet.left);
        });
      });

      test('should lead to what waits only from him', () async {
        await bubble.addNews('trip', (at: DateTime(2027), messageId: 7));
        pip.render(_frame(hasChat: true));
        await settle();

        await sheet.open(resume: true);
        await sheet.close();
        await sheet.open(resume: false);

        expect(openings, const [
          AssistantOpened(resume: true, conversationId: 'trip'),
          AssistantOpened(resume: false),
        ]);
      });

      test('should work if his memory fails', () async {
        await settle();
        preferences.isBroken = true;

        await sheet.open(resume: true);

        expect(openings, const [AssistantOpened(resume: true)]);
      });

      test('should start over without him on the screen', () async {
        await settle();

        await sheet.toggle();

        expect(openings, const [
          AssistantOpened(resume: false, startsOver: true),
        ]);
      });
    });

    test('should wait after the sheet led to Apollo, until the shortcut is '
        'used', () async {
      await store('paired', true);
      await settle();

      pip.stay();
      await settle();
      expect(shown(), hasLength(1));

      sheet.events.listen((event) {
        if (event is AssistantClosed) scheduleMicrotask(sheet.left);
      });
      await sheet.toggle();
      await settle();
      await sheet.toggle();
      await settle();
      expect(shown(), isEmpty);
    });

    test('should remember that he was dismissed', () async {
      await keep();
      await settle();

      await sheet.dismiss();
      await settle();

      expect(await stored.getBool('dismissed'), isTrue);
    });

    test('should stay after a call that was hung up beside him', () async {
      await store('paired', true);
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
      await bubble.setPipHat(PipHat.crown);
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
          await keep();
          await sheet.open(resume: true);
          await settle();
          await drop();

          await bubble.setPipHat(PipHat.none);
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
