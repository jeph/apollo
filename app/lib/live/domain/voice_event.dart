import 'package:apollo/live/domain/call_end.dart';
import 'package:meta/meta.dart';

@immutable
sealed class VoiceEvent {
  const new();
}

final class CallReady extends VoiceEvent {
  const new();
}

final class UserStartedSpeaking extends VoiceEvent {
  const new();
}

final class UserStoppedSpeaking extends VoiceEvent {
  const new();
}

/// `text` is everything the user has said in this turn so far.
final class UserSaid extends VoiceEvent {
  const new({required this.turnId, required this.text, required this.isFinal});

  final String turnId;
  final String text;
  final bool isFinal;

  @override
  bool operator ==(Object other) =>
      other is UserSaid &&
      turnId == other.turnId &&
      text == other.text &&
      isFinal == other.isFinal;

  @override
  int get hashCode => Object.hash(turnId, text, isFinal);
}

final class VoiceStartedSpeaking extends VoiceEvent {
  const new();
}

final class VoiceStoppedSpeaking extends VoiceEvent {
  const new();
}

enum VoiceTurn { ongoing, finished, cutOff }

/// `text` is everything the voice has said in this turn so far. A turn can
/// begin with one thing and go on to a result.
final class VoiceSaid extends VoiceEvent {
  const new({required this.turnId, required this.text, required this.turn});

  final String turnId;
  final String text;
  final VoiceTurn turn;

  @override
  bool operator ==(Object other) =>
      other is VoiceSaid &&
      turnId == other.turnId &&
      text == other.text &&
      turn == other.turn;

  @override
  int get hashCode => Object.hash(turnId, text, turn);
}

final class RequestHandedOver extends VoiceEvent {
  const new({required this.id, required this.text});

  final String id;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is RequestHandedOver && id == other.id && text == other.text;

  @override
  int get hashCode => Object.hash(id, text);
}

/// How much voice time this call has used so far.
final class AllowanceUsed extends VoiceEvent {
  const new(this.voiceTime);

  final Duration voiceTime;

  @override
  bool operator ==(Object other) =>
      other is AllowanceUsed && voiceTime == other.voiceTime;

  @override
  int get hashCode => voiceTime.hashCode;
}

final class CallEnded extends VoiceEvent {
  const new(this.reason);

  final CallEnd reason;

  @override
  bool operator ==(Object other) =>
      other is CallEnded && reason == other.reason;

  @override
  int get hashCode => reason.hashCode;
}
