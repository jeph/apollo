import 'dart:async';

import 'package:apollo/assistant/data/shared_preferences_assistant_switch.dart';
import 'package:apollo/assistant/presentation/assistant_switch_controller.dart';
import 'package:apollo/desktop/domain/status_icon.dart';
import 'package:apollo/desktop/presentation/assistant_entrances.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  late _StatusIcon icon;
  late List<String> calls;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    icon = _StatusIcon();
    calls = [];
  });

  Future<AssistantSwitchController> start() async {
    final assistant = await AssistantSwitchController.load(
      SharedPreferencesAssistantSwitch(SharedPreferencesAsync()),
    );
    AssistantEntrances(
      assistant: assistant,
      icon: icon,
      openAssistant: () async => calls.add('open assistant'),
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
