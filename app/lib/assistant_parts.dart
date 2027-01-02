import 'dart:async';

import 'package:apollo/android_control/data/method_channel_android_control.dart';
import 'package:apollo/android_control/data/shared_preferences_android_control_preferences.dart';
import 'package:apollo/android_control/domain/android_control_ports.dart';
import 'package:apollo/assistant/data/android_assistant.dart';
import 'package:apollo/assistant/data/desktop_assistant.dart';
import 'package:apollo/assistant/data/desktop_call_side.dart';
import 'package:apollo/assistant/data/desktop_messages.dart';
import 'package:apollo/assistant/data/desktop_pip.dart';
import 'package:apollo/assistant/data/desktop_screen.dart';
import 'package:apollo/assistant/data/desktop_sheet.dart';
import 'package:apollo/assistant/data/pip_place_store.dart';
import 'package:apollo/assistant/domain/assistant_bubble.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/desktop/data/mac_displays.dart';
import 'package:apollo/desktop/data/mac_floating_windows.dart';
import 'package:apollo/desktop/data/mac_global_shortcut.dart';
import 'package:apollo/desktop/data/method_channel_login_item.dart';
import 'package:apollo/desktop/data/method_channel_status_icon.dart';
import 'package:apollo/desktop/data/shared_preferences_shortcut.dart';
import 'package:apollo/desktop/domain/computer_state.dart';
import 'package:apollo/desktop/domain/global_shortcut.dart';
import 'package:apollo/desktop/domain/login_item.dart';
import 'package:apollo/desktop/domain/status_icon.dart';
import 'package:apollo/desktop/presentation/assistant_shortcut.dart';
import 'package:apollo/desktop/presentation/shortcut_keys.dart';
import 'package:apollo/live/data/android_headset_button.dart';
import 'package:apollo/live/data/android_live_microphone.dart';
import 'package:apollo/live/data/desktop_live_microphone.dart';
import 'package:apollo/live/data/desktop_microphone.dart';
import 'package:apollo/live/data/voice_line.dart';
import 'package:apollo/live/data/web_rtc_library.dart';
import 'package:apollo/live/data/web_rtc_voice_line.dart';
import 'package:apollo/live/domain/call_kind.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/pilot/data/android_pilot_device.dart';
import 'package:apollo/pilot/data/desktop_pilot_device.dart';
import 'package:apollo/pilot/data/desktop_pilot_screen.dart';
import 'package:apollo/pilot/data/ink_window.dart';
import 'package:apollo/pilot/data/mac_computer_apps.dart';
import 'package:apollo/pilot/data/mac_computer_hands.dart';
import 'package:apollo/pilot/data/mac_pilot_limits.dart';
import 'package:apollo/pilot/data/mac_screen_reader.dart';
import 'package:apollo/pilot/data/mac_screen_share.dart';
import 'package:apollo/pilot/data/mac_user_activity.dart';
import 'package:apollo/pilot/data/web_rtc_pilot_line.dart';
import 'package:apollo/pilot/domain/pilot_device.dart';
import 'package:apollo/shared/drawing/drawing_shaders.dart';
import 'package:apollo/shared/microphone.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show Helper;
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

/// What the platform brings to the assistant, Live and Pilot. Null is what it
/// can't do.
typedef AssistantParts = ({
  AssistantPlatform platform,
  AndroidControlPorts? androidControl,
  AndroidHeadsetButton? headset,
  LiveMicrophone microphone,
  Future<VoiceLine> Function() openVoiceLine,
  PilotDevice pilotDevice,

  /// What the assistant's sheet offers.
  List<CallKind> callKinds,
  DesktopEntrances? desktop,
});

/// The assistant's own window on a computer, and how the user reaches it.
typedef DesktopEntrances = ({
  DesktopSheet sheet,
  DesktopPip pip,
  DesktopCallSide callSide,
  DesktopMessages messages,
  void Function(void Function() hangUp) onDeparture,
  DesktopPilotDevice pilot,
  DesktopPilotScreen pilotScreen,
  StatusIcon statusIcon,
  AssistantShortcut shortcut,
  LoginItem loginItem,
});

/// Null where Apollo has no assistant. On the Mac, only a debug build started
/// with `--dart-define=APOLLO_DESKTOP_ASSISTANT=true` has one.
AssistantParts? assistantParts({
  required SharedPreferencesAsync preferences,
  required Microphone microphone,
  required Future<void> Function() pausePlayback,
  required String appName,
  required Future<void> Function() openWindow,
  required AssistantBubbleRepository bubble,
  required String Function() agentName,
  required String Function() newId,
  required double Function() sheetPixelRatio,

  /// Null on a phone.
  required ComputerStateSource? computer,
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
  TargetPlatform.macOS
      when computer != null && isDebugBuild && isDesktopAskedFor =>
    _macParts(
      preferences,
      microphone,
      bubble,
      agentName: agentName,
      sheetPixelRatio: sheetPixelRatio,
      pausePlayback: pausePlayback,
      appName: appName,
      openWindow: openWindow,
      newId: newId,
      computer: computer,
    ),
  _ => null,
};

const _microphoneLoudness = 'apollo/live-microphone-loudness';

Future<VoiceLine> _openVoiceLine({
  required Future<void> Function(bool isMuted) muteMicrophone,
}) => WebRtcVoiceLine.open(
  muteMicrophone: muteMicrophone,
  microphoneLoudness: const EventChannel(_microphoneLoudness),
  voiceLoudness: const EventChannel('apollo/live-voice-loudness'),
);

Future<void> _muteOnMac(bool isMuted) =>
    const MethodChannel('apollo/live-mute').invokeMethod<void>('set', isMuted);

AssistantParts _macParts(
  SharedPreferencesAsync preferences,
  Microphone microphone,
  AssistantBubbleRepository bubble, {
  required String Function() agentName,
  required double Function() sheetPixelRatio,
  required Future<void> Function() pausePlayback,
  required String appName,
  required Future<void> Function() openWindow,
  required String Function() newId,
  required ComputerStateSource computer,
}) {
  const device = DesktopMicrophone(AudioRecorder.new);
  final windows = MacFloatingWindows(
    const MethodChannel('apollo/floating-windows'),
  );
  final displays = MacDisplays(const MethodChannel('apollo/displays'));
  final sheet = DesktopSheet(windows: windows, displays: displays);
  final pip = DesktopPip(
    windows: windows,
    displays: displays,
    bubble: bubble,
    sheet: sheet,
    place: PipPlaceStore(preferences),
    computer: computer,
    shaders: DrawingShaders(compile: compileOnSecondEngine),
    agentName: agentName,
    sheetPixelRatio: sheetPixelRatio,
  );
  final shortcut = AssistantShortcut(
    system: MacGlobalShortcut(const MethodChannel('apollo/shortcut')),
    repository: SharedPreferencesShortcut(preferences),
    usual: KeyCombination(
      key: PhysicalKeyboardKey.space.usbHidUsage,
      name: 'Space',
      alt: true,
      shift: true,
    ),
  );
  final callSide = DesktopCallSide(
    windows: windows,
    displays: displays,
    seat: pip.seat,
    tell: sheet.tell,
  );
  final messages = DesktopMessages(
    windows: windows,
    displays: displays,
    // The Mac never answers an announcement, so nothing may wait for it.
    announce: (text) => unawaited(
      SemanticsService.sendAnnouncement(
        PlatformDispatcher.instance.implicitView!,
        text,
        TextDirection.ltr,
      ),
    ),
  );
  pip.onCallTap = callSide.toggleButtons;
  final screen = DesktopPilotScreen(
    windows: windows,
    displays: displays,
    computer: computer,
    castMagic: pip.castMagic,
  );
  final clock = Stopwatch()..start();
  final pilot = DesktopPilotDevice(
    displays: displays,
    computer: computer,
    share: MacScreenShare(
      const MethodChannel('apollo/screen-share'),
      prepareWebRtc: prepareWebRtc,
    ),
    parts: (
      hands: const MacComputerHands(MethodChannel('apollo/computer-hands')),
      apps: const MacComputerApps(MethodChannel('apollo/computer-apps')),
      reader: const MacScreenReader(MethodChannel('apollo/screen-reader')),
      screen: screen,
      ink: InkWindow(windows),
    ),
    activity: MacUserActivity(const EventChannel('apollo/user-activity')),
    limits: const MacPilotLimits(EventChannel('apollo/pilot-freedom')),
    hideSheet: sheet.hideFromPictures,
    openLine: (screen, picture) => WebRtcPilotLine.open(
      screen: screen,
      picture: picture,
      muteMicrophone: _muteOnMac,
      microphoneLoudness: const EventChannel(_microphoneLoudness),
    ),
    newId: newId,
    now: () => clock.elapsed,
    startTimer: Timer.new,
  );
  return (
    platform: DesktopAssistant(
      () => macSystem(describeKeys(shortcut.keys)),
      sheet: sheet,
      pip: pip,
      callSide: callSide,
      messages: messages,
      displays: displays,
      computer: computer,
      microphone: device,
      microphoneSettings: macMicrophoneSettings,
      screen: const DesktopScreen(MethodChannel('apollo/screenshots')),
      screenSettings: macScreenSettings,
      controlSettings: macControlSettings,
      launch: launchUrl,
      openApp: openWindow,
    ),
    androidControl: null,
    headset: null,
    microphone: DesktopLiveMicrophone(
      device,
      microphone,
      const EventChannel('apollo/live-microphone-watch'),
      pausePlayback: pausePlayback,
    ),
    openVoiceLine: () => _openVoiceLine(muteMicrophone: _muteOnMac),
    pilotDevice: pilot,
    callKinds: CallKind.values,
    desktop: (
      sheet: sheet,
      pip: pip,
      callSide: callSide,
      messages: messages,
      onDeparture: (hangUp) {
        const MethodChannel('apollo/live-departure')
            .setMethodCallHandler((call) async {
              if (call.method == 'left') hangUp();
            });
      },
      pilot: pilot,
      pilotScreen: screen,
      statusIcon: MethodChannelStatusIcon(
        const MethodChannel('apollo/status-icon'),
        appName: appName,
      ),
      shortcut: shortcut,
      loginItem: const MethodChannelLoginItem(
        MethodChannel('apollo/login-item'),
      ),
    ),
  );
}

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
    openVoiceLine: () =>
        _openVoiceLine(muteMicrophone: Helper.setMicrophoneMuted),
    pilotDevice: AndroidPilotDevice(
      const MethodChannel('apollo/pilot'),
      prepareWebRtc: prepareWebRtc,
    ),
    callKinds: CallKind.values,
    desktop: null,
  );
}
