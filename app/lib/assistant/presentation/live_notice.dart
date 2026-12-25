import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/live_microphone.dart';
import 'package:material_ui/material_ui.dart';

/// What the user can do about a [LiveNotice] with one tap.
enum LiveRemedy {
  retry('Try again'),
  allowMicrophone('Allow'),
  allowBubble('Allow'),
  openSettings('Open settings');

  new(this.label);

  final String label;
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

const _checkInternet = 'Check the phone’s internet.';

const LiveNotice microphoneBlockedNotice = (
  icon: Icons.mic_off_outlined,
  title: 'Android keeps the microphone off for Apollo',
  detail: 'Allow it under Permissions in Android’s settings.',
  remedy: LiveRemedy.openSettings,
);

LiveNotice bubbleBlockedNotice(String agentName) => (
  icon: Icons.bubble_chart_outlined,
  title: 'Live needs its bubble',
  detail:
      'It shows that $agentName listens, and lets you mute and hang up. Allow '
      '“Display over other apps” in Android’s settings.',
  remedy: LiveRemedy.allowBubble,
);

extension LiveNoticeText on LiveNotice {
  /// All of it in one line.
  String get text => [title, ?detail].join('. ');
}

/// Why a Live call ended or never started. Null when the user ended it or it
/// had gone quiet.
LiveNotice? liveNotice(
  CallEnd end, {
  required ChatConnectionSnapshot connection,
  required bool isUnpaired,
  required DateTime now,
  required String agentName,
}) => switch (end) {
  HungUp() || WentQuiet() => null,
  TimeLimitReached() => (
    icon: Icons.schedule_rounded,
    title: 'This call got as long as OpenAI allows',
    detail: null,
    remedy: LiveRemedy.retry,
  ),
  ConnectionLost() when connection.isConnected => (
    icon: Icons.cloud_off_rounded,
    title: 'Live lost its connection to OpenAI',
    detail: _checkInternet,
    remedy: LiveRemedy.retry,
  ),
  ConnectionLost() => (
    icon: Icons.cloud_off_rounded,
    title: 'Live ended because the phone lost its connection',
    detail: null,
    remedy: LiveRemedy.retry,
  ),
  CallUnavailable() when connection.isConnected => (
    icon: Icons.cloud_off_rounded,
    title: 'Live couldn’t start',
    detail: _checkInternet,
    remedy: LiveRemedy.retry,
  ),
  CallUnavailable() when isUnpaired => (
    icon: Icons.phonelink_off_rounded,
    title: 'This phone is no longer paired',
    detail: 'Open Apollo to pair it with Hermes again.',
    remedy: null,
  ),
  CallUnavailable() => (
    icon: Icons.cloud_off_rounded,
    title: 'Live needs a connection to Hermes',
    detail: connection.isRelayUnreachable
        ? _checkInternet
        : 'Check that your Hermes computer is on.',
    remedy: LiveRemedy.retry,
  ),
  NotSupported() => (
    icon: Icons.update_rounded,
    title: 'Live needs a newer Hermes',
    detail: 'Update Hermes and its Apollo plugin on your Hermes computer.',
    remedy: null,
  ),
  NotSignedIn() => (
    icon: Icons.account_circle_outlined,
    title: 'Hermes isn’t signed in to ChatGPT',
    detail: liveSignInHelp,
    remedy: LiveRemedy.retry,
  ),
  UsedUp(:final resetsAt) => (
    icon: Icons.schedule_rounded,
    title: 'Your ChatGPT voice is used up',
    detail: [
      if (resetsAt != null) 'It’s back ${_whenBack(resetsAt.toLocal(), now)}.',
      'You can keep typing.',
    ].join(' '),
    remedy: null,
  ),
  CallRefused(:final providerMessage) => (
    icon: Icons.error_outline_rounded,
    title: 'OpenAI didn’t start Live',
    detail: providerMessage,
    remedy: LiveRemedy.retry,
  ),
  MicrophoneRefused(:final reason) => switch (reason) {
    LiveMicrophoneRefusal.permission => (
      icon: Icons.mic_off_outlined,
      title: 'Live needs the microphone',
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
      title: 'Live can’t start during a phone call',
      detail: null,
      remedy: null,
    ),
    LiveMicrophoneRefusal.background || LiveMicrophoneRefusal.unavailable => (
      icon: Icons.mic_off_outlined,
      title: 'Live couldn’t use the microphone',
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
