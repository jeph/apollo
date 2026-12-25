import 'dart:async';

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/presentation/assistant_live.dart';
import 'package:apollo/assistant/presentation/live_settings_screen.dart';
import 'package:apollo/chat/domain/chat_service.dart';
import 'package:apollo/live/domain/live_settings.dart';
import 'package:apollo/live/domain/live_setup.dart';

import '../live/domain/fake_live_microphone.dart';
import '../live/domain/fake_screen_reader.dart';
import '../live/domain/fake_screen_share.dart';
import '../live/domain/fake_telling_judge.dart';
import 'assistant_fakes.dart';

/// For an assistant that nobody talks to.
Future<AssistantLive> idleLive(
  AssistantPlatform platform,
  ChatService service,
) async => AssistantLive(
  platform: platform,
  microphone: FakeLiveMicrophone(),
  openChat: (_) => throw UnimplementedError(),
  createVoice: (_) => throw UnimplementedError(),
  judge: FakeTellingJudge(),
  service: service,
  introduction: MemoryLiveIntroductionRepository(),
  settings: await LiveSettings.load(MemoryLivePreferencesRepository()),
  screen: (share: FakeScreenShare(), reader: FakeScreenReader()),
  startTimer: Timer.new,
  now: DateTime.now,
  agentName: () => 'Apollo',
);

Future<LiveSettingsPorts> memoryLiveSettings() async => (
  settings: await LiveSettings.load(MemoryLivePreferencesRepository()),
  setup: FakeLiveSetup(),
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
