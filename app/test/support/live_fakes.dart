import 'dart:async';

import 'package:apollo/android_control/domain/android_control.dart';
import 'package:apollo/android_control/domain/android_control_preferences.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/assistant_preferences.dart';
import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/assistant/domain/last_assistant_view.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_live.dart';
import 'package:apollo/assistant/presentation/live_settings_screen.dart';
import 'package:apollo/chat/domain/chat_service.dart';
import 'package:apollo/live/domain/call_kind.dart';
import 'package:apollo/live/domain/live_settings.dart';
import 'package:apollo/live/domain/live_setup.dart';

import '../live/domain/fake_headset.dart';
import '../live/domain/fake_live_microphone.dart';
import '../live/domain/fake_telling_judge.dart';
import 'android_control_fakes.dart';
import 'appearance_fakes.dart';
import 'assistant_fakes.dart';
import 'chat_fakes.dart';

/// For an assistant that nobody talks to.
Future<AssistantLive> idleLive(
  AssistantPlatform platform,
  ChatService service,
) async => AssistantLive(
  platform: platform,
  microphone: FakeLiveMicrophone(),
  headset: FakeHeadset(),
  openChat: (_, _) => throw UnimplementedError(),
  createVoice: (_, _) => throw UnimplementedError(),
  judge: FakeTellingJudge(),
  service: service,
  introduction: MemoryLiveIntroductionRepository(),
  settings: await LiveSettings.load(MemoryLivePreferencesRepository()),
  startTimer: Timer.new,
  now: DateTime.now,
  agentName: () => 'Apollo',
);

Future<LiveSettingsPorts> memoryLiveSettings() async => (
  settings: await LiveSettings.load(MemoryLivePreferencesRepository()),
  setup: FakeLiveSetup(),
  headset: FakeHeadset(),
);

final class MemoryLivePreferencesRepository
    implements LivePreferencesRepository {
  new([this.stored = defaultLivePreferences]);

  LivePreferences stored;
  bool saves = true;

  @override
  Future<LivePreferences> load() async => stored;

  @override
  Future<void> save(LivePreferences preferences) async {
    if (!saves) throw const FormatException();
    stored = preferences;
  }
}

final class FakeLiveSetup implements LiveSetupSource {
  LiveSetup setup = (
    isSignedIn: true,
    voices: ['juniper', 'maple', 'sol'],
    defaultVoice: 'juniper',
  );
  LiveSetupFailure? failure;

  @override
  Future<LiveSetup> load() async {
    if (failure case final failure?) throw failure;
    return setup;
  }
}

Future<AssistantController> buildTestAssistant(
  TestChatStack stack,
  FakeAssistantPlatform platform, {
  AssistantPreferencesRepository? preferences,
  AndroidControlPlatform? androidControl,
  AndroidControlPreferencesRepository? androidControlPreferences,
  AssistantLive? live,
  List<CallKind> callKinds = CallKind.values,
}) async => AssistantController(
  createChat: stack.controller.createView,
  platform: platform,
  preferences: preferences ?? MemoryAssistantPreferencesRepository(),
  isPaired: () => true,
  shelf: await ChatShelf.load(
    MemoryChatShelfRepository(),
    now: stack.clock.now,
  ),
  lastView: await LastAssistantView.load(MemoryAssistantViewRepository()),
  appearance: AppearanceController(repository: MemoryAppearanceRepository()),
  androidControl: (
    platform: androidControl ?? FakeAndroidControl(),
    preferences:
        androidControlPreferences ??
        MemoryAndroidControlPreferencesRepository(),
  ),
  live: live ?? await idleLive(platform, stack.service),
  callKinds: callKinds,
  autoDismiss: await memoryAutoDismiss(),
  startTimer: Timer.new,
);
