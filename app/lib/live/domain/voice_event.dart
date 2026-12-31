import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/shared/value_equality.dart';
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
}) extends VoiceEvent with ValueEquality {
  @override
  List<Object?> get fields => [turnId, text, isFinal];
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
}) extends VoiceEvent with ValueEquality {
  @override
  List<Object?> get fields => [turnId, text, turn];
}

/// The voice does something itself, so the call isn't quiet.
final class const VoiceActed() extends VoiceEvent;

final class const RequestHandedOver({
  required final String id,
  required final String text,
}) extends VoiceEvent with ValueEquality {
  @override
  List<Object?> get fields => [id, text];
}

final class const CallEnded(final CallEnd reason)
    extends VoiceEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [reason];
}
