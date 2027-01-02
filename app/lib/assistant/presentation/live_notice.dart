import 'package:apollo/assistant/domain/assistant_system.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/call_kind.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:apollo/shared/wording.dart';
import 'package:material_ui/material_ui.dart';

/// What the user can do about a [LiveNotice] with one tap.
enum LiveRemedy(final String label) {
  retry('Try again'),
  allowMicrophone('Allow'),
  allowBubble('Allow'),
  openSettings('Open settings'),
  turnOnControl('Open settings'),
  allowScreen('Open settings'),
}

typedef LiveNotice = ({
  IconData icon,
  String title,
  String? detail,
  LiveRemedy? remedy,
});

/// How to sign Hermes in to ChatGPT.
const liveSignInHelp =
    'Run “hermes auth add openai-codex” on your Hermes computer and sign in '
    'with your ChatGPT account.';

String _checkInternet(AssistantSystem system) =>
    'Check the ${system.device}’s internet.';

LiveNotice microphoneBlockedNotice(AssistantSystem system) => (
  icon: Icons.mic_off_outlined,
  title: '${system.name} keeps the microphone off for Apollo',
  detail: system.microphoneHelp,
  remedy: LiveRemedy.openSettings,
);

LiveNotice bubbleBlockedNotice(
  CallKind kind,
  AssistantSystem system,
  String agentName,
) => (
  icon: Icons.bubble_chart_outlined,
  title: '${kind.label} needs its bubble',
  detail: [
    'It shows that $agentName listens, and lets you mute and hang up.',
    ?system.bubbleHelp,
  ].join(' '),
  remedy: LiveRemedy.allowBubble,
);

LiveNotice _controlOffNotice(
  CallKind kind,
  ({String name, String help}) control,
) => (
  icon: Icons.accessibility_new_rounded,
  title: '${kind.label} needs ${control.name}',
  detail: control.help,
  remedy: LiveRemedy.turnOnControl,
);

extension LiveNoticeText on LiveNotice {
  /// All of it in one line.
  String get text => [title, ?detail].join('. ');
}

/// Why a call ended or never started. Null when the user ended it.
LiveNotice? liveNotice(
  CallEnd end, {
  required CallKind kind,
  required AssistantSystem system,
  required ChatConnectionSnapshot connection,
  required bool isUnpaired,
  required DateTime now,
  required String agentName,
}) => switch (end) {
  HungUp() => null,
  WentQuiet(:final quietTime) => (
    icon: Icons.schedule_rounded,
    title:
        '${kind.label} hung up after '
        '${counted(quietTime.inMinutes, 'quiet minute')}',
    detail: null,
    remedy: null,
  ),
  TimeLimitReached() => (
    icon: Icons.schedule_rounded,
    title: 'This call got as long as OpenAI allows',
    detail: null,
    remedy: LiveRemedy.retry,
  ),
  ConnectionLost() when connection.isConnected => (
    icon: Icons.cloud_off_rounded,
    title: '${kind.label} lost its connection to OpenAI',
    detail: _checkInternet(system),
    remedy: LiveRemedy.retry,
  ),
  ConnectionLost() => (
    icon: Icons.cloud_off_rounded,
    title:
        '${kind.label} ended because the ${system.device} lost its connection',
    detail: null,
    remedy: LiveRemedy.retry,
  ),
  CallUnavailable() when connection.isConnected => (
    icon: Icons.cloud_off_rounded,
    title: '${kind.label} couldn’t start',
    detail: _checkInternet(system),
    remedy: LiveRemedy.retry,
  ),
  CallUnavailable() when isUnpaired => (
    icon: Icons.phonelink_off_rounded,
    title: 'This ${system.device} is no longer paired',
    detail: 'Open Apollo to pair it with Hermes again.',
    remedy: null,
  ),
  CallUnavailable() => (
    icon: Icons.cloud_off_rounded,
    title: '${kind.label} needs a connection to Hermes',
    detail: connection.isRelayUnreachable
        ? _checkInternet(system)
        : 'Check that your Hermes computer is on.',
    remedy: LiveRemedy.retry,
  ),
  NotSignedIn() => (
    icon: Icons.account_circle_outlined,
    title: 'Hermes isn’t signed in to ChatGPT',
    detail: liveSignInHelp,
    remedy: LiveRemedy.retry,
  ),
  UsedUp(:final resetsAt) => (
    icon: Icons.schedule_rounded,
    title: switch (kind) {
      CallKind.live => 'Your ChatGPT voice is used up',
      CallKind.pilot => 'Your ChatGPT allowance for Pilot is used up',
    },
    detail:
        'It’s back ${_whenBack(resetsAt.toLocal(), now)}. '
        'You can keep typing.',
    remedy: null,
  ),
  CallRefused(:final providerMessage) => (
    icon: Icons.error_outline_rounded,
    title: 'OpenAI didn’t start ${kind.label}',
    detail: providerMessage,
    remedy: LiveRemedy.retry,
  ),
  DeviceControlOff() => _controlOffNotice(kind, system.deviceControl!),
  ScreenNotShared() => (
    icon: Icons.screen_share_outlined,
    title: '${kind.label} needs to see your screen',
    detail: system.screenAccess?.help,
    remedy: system.screenAccess == null
        ? LiveRemedy.retry
        : LiveRemedy.allowScreen,
  ),
  ScreenSharingStopped() => (
    icon: Icons.stop_screen_share_outlined,
    title: '${kind.label} ended because you stopped sharing your screen',
    detail: null,
    remedy: LiveRemedy.retry,
  ),
  DisplayGone() => (
    icon: Icons.desktop_windows_outlined,
    title: '${kind.label} ended because its display was disconnected',
    detail: null,
    remedy: LiveRemedy.retry,
  ),
  MicrophoneRefused(:final reason) => switch (reason) {
    LiveMicrophoneRefusal.permission => (
      icon: Icons.mic_off_outlined,
      title: '${kind.label} needs the microphone',
      detail: 'Otherwise $agentName can’t hear you.',
      remedy: LiveRemedy.allowMicrophone,
    ),
    LiveMicrophoneRefusal.inUse => (
      icon: Icons.mic_off_outlined,
      title: 'Finish your voice message first',
      detail: null,
      remedy: null,
    ),
    LiveMicrophoneRefusal.call => (
      icon: Icons.mic_off_outlined,
      title: '${kind.label} can’t start during a phone call',
      detail: null,
      remedy: null,
    ),
    LiveMicrophoneRefusal.missing => (
      icon: Icons.mic_off_outlined,
      title: '${kind.label} needs a microphone',
      detail: 'Connect one to your ${system.device}.',
      remedy: LiveRemedy.retry,
    ),
    LiveMicrophoneRefusal.changed => (
      icon: Icons.mic_off_outlined,
      title: '${kind.label} ended because your microphone or speaker changed',
      detail: null,
      remedy: LiveRemedy.retry,
    ),
    LiveMicrophoneRefusal.unavailable => (
      icon: Icons.mic_off_outlined,
      title: '${kind.label} couldn’t use the microphone',
      detail: null,
      remedy: LiveRemedy.retry,
    ),
  },
};

String _whenBack(DateTime time, DateTime now) {
  final clock = formatClockTime(time);
  return isSameLocalDay(time, now)
      ? 'at $clock'
      : 'on ${formatLongCalendarDate(time)} at $clock';
}
