import 'package:apollo/live/domain/call_end.dart';
import 'package:meta/meta.dart';

@immutable
sealed class const VoiceEvent();

final class const CallReady() extends VoiceEvent;

final class const UserStartedSpeaking() extends VoiceEvent;

final class const UserStoppedSpeaking() extends VoiceEvent;

/// `text` is everything the user has said in this turn so far.
final class const UserSaid({
  required final String turnId,
  required final String text,
  required final bool isFinal,
}) extends VoiceEvent {
  @override
  bool operator ==(Object other) =>
      other is UserSaid &&
      turnId == other.turnId &&
      text == other.text &&
      isFinal == other.isFinal;

  @override
  int get hashCode => Object.hash(turnId, text, isFinal);
}

final class const VoiceStartedSpeaking() extends VoiceEvent;

final class const VoiceStoppedSpeaking() extends VoiceEvent;

enum VoiceTurn { ongoing, finished, cutOff }

/// `text` is everything the voice has said in this turn so far. A turn can
/// begin with one thing and go on to a result.
final class const VoiceSaid({
  required final String turnId,
  required final String text,
  required final VoiceTurn turn,
}) extends VoiceEvent {
  @override
  bool operator ==(Object other) =>
      other is VoiceSaid &&
      turnId == other.turnId &&
      text == other.text &&
      turn == other.turn;

  @override
  int get hashCode => Object.hash(turnId, text, turn);
}

final class const RequestHandedOver({
  required final String id,
  required final String text,
}) extends VoiceEvent {
  @override
  bool operator ==(Object other) =>
      other is RequestHandedOver && id == other.id && text == other.text;

  @override
  int get hashCode => Object.hash(id, text);
}

final class const CallEnded(final CallEnd reason) extends VoiceEvent {
  @override
  bool operator ==(Object other) =>
      other is CallEnded && reason == other.reason;

  @override
  int get hashCode => reason.hashCode;
}
