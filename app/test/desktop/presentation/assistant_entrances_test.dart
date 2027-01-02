import 'dart:async';

import 'package:apollo/assistant/data/shared_preferences_assistant_switch.dart';
import 'package:apollo/assistant/presentation/assistant_switch_controller.dart';
import 'package:apollo/desktop/domain/global_shortcut.dart';
import 'package:apollo/desktop/domain/status_icon.dart';
import 'package:apollo/desktop/presentation/assistant_entrances.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _keys = KeyCombination(key: 44, alt: true, shift: true);

void main() {
  late _StatusIcon icon;
  late _Shortcut shortcut;
  late List<String> calls;
  late AssistantEntrances entrances;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    icon = _StatusIcon();
    shortcut = _Shortcut();
    calls = [];
  });

  Future<AssistantSwitchController> start() async {
    final assistant = await AssistantSwitchController.load(
      SharedPreferencesAssistantSwitch(SharedPreferencesAsync()),
    );
    entrances = AssistantEntrances(
      assistant: assistant,
      icon: icon,
      shortcut: shortcut,
      keys: _keys,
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

    for (final (choice, call) in [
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
      shortcut.isFree = false;
      final assistant = await start();

      await assistant.turn(on: true);
      await pumpEventQueue();
      expect(entrances.isShortcutRefused.value, isTrue);

      await assistant.turn(on: false);
      expect(entrances.isShortcutRefused.value, isFalse);
    });
  });
}

final class _StatusIcon() implements StatusIcon {
  final chosen = StreamController<StatusIconChoice>.broadcast(sync: true);
  bool isShown = false;

  @override
  Stream<StatusIconChoice> get choices => chosen.stream;

  @override
  Future<void> show() async => isShown = true;

  @override
  Future<void> hide() async => isShown = false;
}

final class _Shortcut() implements GlobalShortcut {
  final pressed = StreamController<void>.broadcast(sync: true);
  bool isFree = true;
  KeyCombination? claimed;

  @override
  Stream<void> get presses => pressed.stream;

  @override
  Future<bool> claim(KeyCombination keys) async {
    claimed = isFree ? keys : null;
    return isFree;
  }

  @override
  Future<void> release() async => claimed = null;
}
