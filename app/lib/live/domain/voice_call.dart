import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/voice_event.dart';

/// One call. Commands do nothing once it has ended.
abstract interface class VoiceCall {
  /// Starts when subscribed. [CallEnded] is the last event, also when the call
  /// couldn't start.
  Stream<VoiceEvent> start();

  /// How loud the user is, from 0 to 1.
  Stream<double> get microphoneLevel;

  /// Before [CallReady], this decides whether the microphone starts muted.
  Future<void> setMuted({required bool muted});

  /// Asks the voice to tell the user. Only [VoiceSaid] shows whether it did.
  /// `requestId` is null for news nobody asked for.
  Future<void> say(String result, {String? requestId});

  /// Lets the voice know without telling the user.
  Future<void> note(String text, {String? requestId});

  /// Also stops a call that is still starting. The microphone is free when this
  /// completes.
  Future<void> hangUp();
}

abstract interface class CallStarter {
  /// Exchanges the phone's connection offer for the provider's answer. Throws a
  /// [CallFailure]. The provider picks the voice when `voice` is null.
  Future<String> answer(
    String offer, {
    required String conversationId,
    String? voice,
  });
}
