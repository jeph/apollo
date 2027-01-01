import 'package:apollo/android_control/data/method_channel_android_control.dart';
import 'package:apollo/android_control/data/shared_preferences_android_control_preferences.dart';
import 'package:apollo/android_control/domain/android_control_ports.dart';
import 'package:apollo/assistant/data/android_assistant.dart';
import 'package:apollo/assistant/data/desktop_assistant.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/live/data/android_headset_button.dart';
import 'package:apollo/live/data/android_live_microphone.dart';
import 'package:apollo/live/data/desktop_live_microphone.dart';
import 'package:apollo/live/data/desktop_time_zone.dart';
import 'package:apollo/live/data/desktop_voice_line.dart';
import 'package:apollo/live/data/voice_line.dart';
import 'package:apollo/live/data/web_rtc_library.dart';
import 'package:apollo/live/data/web_rtc_voice_line.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/pilot/data/android_pilot_device.dart';
import 'package:apollo/pilot/data/desktop_pilot_device.dart';
import 'package:apollo/pilot/domain/pilot_device.dart';
import 'package:apollo/shared/microphone.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What the platform brings to the assistant, Live and Pilot. Null is what it
/// can't do.
typedef AssistantParts = ({
  AssistantPlatform platform,
  AndroidControlPorts? androidControl,
  AndroidHeadsetButton? headset,
  LiveMicrophone microphone,
  Future<VoiceLine> Function() openVoiceLine,
  Future<String?> Function() timeZone,
  PilotDevice pilotDevice,
});

/// Null where Apollo has no assistant. On the Mac, only a debug build started
/// with `--dart-define=APOLLO_DESKTOP_ASSISTANT=true` has one.
AssistantParts? assistantParts({
  required SharedPreferencesAsync preferences,
  required Microphone microphone,
  required Future<void> Function() pausePlayback,
  bool isDebugBuild = kDebugMode,
  bool isDesktopAskedFor = const bool.fromEnvironment(
    'APOLLO_DESKTOP_ASSISTANT',
  ),
}) => switch (defaultTargetPlatform) {
  TargetPlatform.android => _androidParts(
    preferences,
    microphone,
    pausePlayback: pausePlayback,
  ),
  TargetPlatform.macOS when isDebugBuild && isDesktopAskedFor => const (
    platform: DesktopAssistant(macSystem),
    androidControl: null,
    headset: null,
    microphone: DesktopLiveMicrophone(),
    openVoiceLine: openDesktopVoiceLine,
    timeZone: desktopTimeZone,
    pilotDevice: DesktopPilotDevice(),
  ),
  _ => null,
};

AssistantParts _androidParts(
  SharedPreferencesAsync preferences,
  Microphone microphone, {
  required Future<void> Function() pausePlayback,
}) {
  final control = MethodChannelAndroidControl(
    const MethodChannel('apollo/control'),
  );
  return (
    platform: AndroidAssistant(
      const MethodChannel('apollo/assistant'),
      control: control,
    ),
    androidControl: (
      platform: control,
      preferences: SharedPreferencesAndroidControlPreferences(preferences),
    ),
    headset: AndroidHeadsetButton(const MethodChannel('apollo/headset')),
    microphone: AndroidLiveMicrophone(
      const MethodChannel('apollo/live-microphone'),
      microphone,
      pausePlayback: pausePlayback,
    ),
    openVoiceLine: () => WebRtcVoiceLine.open(
      microphoneLoudness: const EventChannel('apollo/live-microphone-loudness'),
      voiceLoudness: const EventChannel('apollo/live-voice-loudness'),
    ),
    timeZone: () =>
        const MethodChannel('apollo/time-zone').invokeMethod<String>('name'),
    pilotDevice: AndroidPilotDevice(
      const MethodChannel('apollo/pilot'),
      prepareWebRtc: prepareWebRtc,
    ),
  );
}
