import 'package:apollo/live/domain/live_microphone.dart';

final class const DesktopLiveMicrophone() implements LiveMicrophone {
  @override
  Stream<LiveMicrophoneEvent> hold({required bool listensThroughout}) =>
      Stream.value(
        const LiveMicrophoneRefused(LiveMicrophoneRefusal.unavailable),
      );

  /// Only an interrupted call resumes, and none gets that far.
  @override
  Future<void> resume() async {}
}
