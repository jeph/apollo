import 'package:apollo/assistant/data/android_assistant.dart';
import 'package:apollo/assistant/data/desktop_assistant.dart';
import 'package:apollo/assistant_parts.dart';
import 'package:apollo/shared/microphone.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/assistant_fakes.dart';
import 'support/desktop_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('The assistant', () {
    setUp(
      () => SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty(),
    );

    AssistantParts? partsOn(
      TargetPlatform platform, {
      required bool isDebugBuild,
      required bool isDesktopAskedFor,
    }) {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      return assistantParts(
        preferences: SharedPreferencesAsync(),
        microphone: Microphone(),
        pausePlayback: () async {},
        appName: 'Apollo',
        openWindow: () async {},
        bubble: MemoryAssistantBubbleRepository(),
        agentName: () => 'Hermes',
        newId: () => 'an-id',
        sheetPixelRatio: () => 1,
        computer: FakeComputer(),
        isDebugBuild: isDebugBuild,
        isDesktopAskedFor: isDesktopAskedFor,
      );
    }

    test('should start on Android in a release build', () {
      final parts = partsOn(
        TargetPlatform.android,
        isDebugBuild: false,
        isDesktopAskedFor: false,
      );

      expect(parts?.platform, isA<AndroidAssistant>());
    });

    test('should start on a Mac in a debug build that asks for it', () {
      final parts = partsOn(
        TargetPlatform.macOS,
        isDebugBuild: true,
        isDesktopAskedFor: true,
      );

      expect(parts?.platform, isA<DesktopAssistant>());
    });

    for (final (build, isDebugBuild, isDesktopAskedFor) in [
      ('a release build, even if asked for', false, true),
      ('a debug build that does not ask for it', true, false),
    ]) {
      test('should not start on a Mac in $build', () {
        expect(
          partsOn(
            TargetPlatform.macOS,
            isDebugBuild: isDebugBuild,
            isDesktopAskedFor: isDesktopAskedFor,
          ),
          isNull,
        );
      });
    }

    for (final platform in [
      TargetPlatform.iOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    ]) {
      test('should not start on ${platform.name}, even if asked for', () {
        expect(
          partsOn(platform, isDebugBuild: true, isDesktopAskedFor: true),
          isNull,
        );
      });
    }
  });
}
