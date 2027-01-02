import 'dart:async';

import 'package:apollo/assistant/data/shared_preferences_assistant_switch.dart';
import 'package:apollo/assistant/presentation/assistant_switch_controller.dart';
import 'package:apollo/desktop/domain/global_shortcut.dart';
import 'package:apollo/desktop/domain/status_icon.dart';
import 'package:apollo/desktop/presentation/assistant_entrances.dart';
import 'package:apollo/desktop/presentation/assistant_shortcut.dart';
import 'package:apollo/live/domain/call_kind.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/shortcut_fakes.dart';

const _keys = KeyCombination(key: 44, name: 'Space', alt: true, shift: true);

void main() {
  late _StatusIcon icon;
  late FakeGlobalShortcut shortcut;
  late AssistantShortcut chosen;
  late List<String> calls;
  late ValueNotifier<CallKind?> call;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    icon = _StatusIcon();
    shortcut = FakeGlobalShortcut();
    calls = [];
    call = ValueNotifier(null);
  });

  Future<AssistantSwitchController> start() async {
    final assistant = await AssistantSwitchController.load(
      SharedPreferencesAssistantSwitch(SharedPreferencesAsync()),
    );
    chosen = AssistantShortcut(
      system: shortcut,
      repository: MemoryShortcutRepository(),
      usual: _keys,
    );
    AssistantEntrances(
      assistant: assistant,
      icon: icon,
      shortcut: chosen,
      call: call,
      hangUp: () async => calls.add('hang up'),
      openAssistant: () async => calls.add('open assistant'),
      toggleAssistant: () async => calls.add('toggle assistant'),
      openApp: () async => calls.add('open app'),
      quit: () async => calls.add('quit'),
      stopAssistant: () async => calls.add('stop assistant'),
    );
    return assistant;
  }

  group('The status icon', () {
    test('should stay away until the assistant is turned on', () async {
      final assistant = await start();
      expect(icon.isShown, isFalse);

      await assistant.turn(on: true);

      expect(icon.isShown, isTrue);
      expect(calls, isEmpty);
    });

    test('should be back after a restart', () async {
      await (await start()).turn(on: true);
      icon = _StatusIcon();

      await start();

      expect(icon.isShown, isTrue);
    });

    test('should leave with everything the assistant does', () async {
      final assistant = await start();
      await assistant.turn(on: true);

      await assistant.turn(on: false);

      expect(icon.isShown, isFalse);
      expect(calls, ['stop assistant']);
    });

    test('should show a call for as long as it lasts', () async {
      await (await start()).turn(on: true);

      call.value = CallKind.pilot;
      expect(icon.call, CallKind.pilot);

      call.value = null;
      expect(icon.isShown, isTrue);
      expect(icon.call, isNull);
    });

    test('should stay away when a call ends after the assistant was turned '
        'off', () async {
      final assistant = await start();
      await assistant.turn(on: true);
      call.value = CallKind.live;

      await assistant.turn(on: false);
      call.value = null;

      expect(icon.isShown, isFalse);
    });

    for (final (choice, call) in [
      (StatusIconChoice.hangUp, 'hang up'),
      (StatusIconChoice.openAssistant, 'open assistant'),
      (StatusIconChoice.openApp, 'open app'),
      (StatusIconChoice.quit, 'quit'),
    ]) {
      test('should $call when that is chosen', () async {
        await (await start()).turn(on: true);

        icon.chosen.add(choice);

        expect(calls, [call]);
      });
    }
  });

  group('The shortcut', () {
    test('should only be claimed while the assistant is on', () async {
      final assistant = await start();
      expect(shortcut.claimed, isNull);

      await assistant.turn(on: true);
      expect(shortcut.claimed, _keys);

      await assistant.turn(on: false);
      expect(shortcut.claimed, isNull);
    });

    test('should open and close the assistant', () async {
      await (await start()).turn(on: true);

      shortcut.pressed.add(null);

      expect(calls, ['toggle assistant']);
    });

    test('should say so when it is refused, until turned off', () async {
      shortcut.taken.add(_keys);
      final assistant = await start();

      await assistant.turn(on: true);
      await pumpEventQueue();
      expect(chosen.isRefused, isTrue);

      await assistant.turn(on: false);
      expect(chosen.isRefused, isFalse);
    });
  });
}

final class _StatusIcon() implements StatusIcon {
  final chosen = StreamController<StatusIconChoice>.broadcast(sync: true);
  bool isShown = false;
  CallKind? call;

  @override
  Stream<StatusIconChoice> get choices => chosen.stream;

  @override
  Future<void> show({required CallKind? call}) async {
    isShown = true;
    this.call = call;
  }

  @override
  Future<void> hide() async => isShown = false;
}
