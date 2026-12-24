import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/live_microphone.dart';

/// Why a Live call ended or never started. Null when the user ended it or it
/// had gone quiet.
String? liveNotice(
  CallEnd end, {
  required bool isConnected,
  required DateTime now,
}) => switch (end) {
  HungUp() || WentQuiet() => null,
  TimeLimitReached() => 'This Live call got as long as OpenAI allows',
  ConnectionLost() when isConnected => 'Live lost its connection to OpenAI',
  ConnectionLost() => 'Live ended because the phone lost its connection',
  CallUnavailable() when isConnected =>
    'Live couldn’t start. Check your internet and try again',
  CallUnavailable() => 'Live needs a connection to Hermes',
  NotSignedIn() => 'Hermes isn’t signed in to ChatGPT, which Live needs',
  UsedUp(:final resetsAt) => [
    'Your ChatGPT plan’s voice is used up',
    if (resetsAt != null) 'It’s back ${_whenBack(resetsAt.toLocal(), now)}',
  ].join('. '),
  CallRefused(:final providerMessage?) =>
    'OpenAI didn’t start Live: $providerMessage',
  CallRefused() => 'OpenAI didn’t start Live',
  MicrophoneRefused(:final reason) => switch (reason) {
    LiveMicrophoneRefusal.permission =>
      'Allow the microphone for Apollo in Android’s settings',
    LiveMicrophoneRefusal.inUse => 'Finish your voice message first',
    LiveMicrophoneRefusal.call => 'Live can’t start during a phone call',
    LiveMicrophoneRefusal.background ||
    LiveMicrophoneRefusal.unavailable => 'Live couldn’t use the microphone',
  },
};

String _whenBack(DateTime time, DateTime now) {
  final clock = formatClockTime(time);
  return isSameLocalDay(time, now)
      ? 'at $clock'
      : 'on ${formatLongCalendarDate(time)} at $clock';
}
