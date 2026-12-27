import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/live/domain/screen_report.dart';
import 'package:apollo/live/domain/telling.dart';
import 'package:apollo/live/domain/voice_event.dart';

/// One call. Once it has ended, every command but [hangUp] does nothing.
abstract interface class VoiceCall() {
  /// Starts when subscribed. [CallEnded] is the last event, also when the call
  /// couldn't start.
  Stream<VoiceEvent> start();

  /// How loud the user is, from 0 to 1, and 0 while muted. Can have several
  /// listeners.
  Stream<double> get microphoneLevel;

  /// How loud the voice is, from 0 to 1.
  Stream<double> get voiceLevel;

  /// Before [CallReady], this decides whether the microphone starts muted.
  Future<void> setMuted({required bool muted});

  /// Whether the user hears the voice.
  Future<void> setAudible({required bool audible});

  /// Asks the voice to tell the user. Only [VoiceSaid] shows whether it did.
  Future<void> say(Telling telling);

  /// Lets the voice know what was too long to tell. Only for a telling the user
  /// has heard, or the voice reads this aloud too.
  Future<void> noteRest(Telling telling);

  /// Lets the voice know without telling the user.
  Future<void> note(String text);

  /// Lets the voice know what the user typed to Hermes during the call.
  Future<void> noteTyped(String text);

  /// Lets the voice know about the user's screen without telling the user.
  Future<void> noteScreen(ScreenReport report);

  /// Also stops a call that is still starting, and follows [CallEnded]. The
  /// microphone is free when this completes.
  Future<void> hangUp();
}

abstract interface class CallStarter() {
  /// Exchanges the phone's connection offer for the provider's answer. Throws a
  /// [CallFailure]. The provider picks the voice when `voice` is null.
  Future<String> answer(String offer, {String? voice});
}
