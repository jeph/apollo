import 'package:meta/meta.dart';

enum SpeechRecognition { ready, download, unsupported }

typedef SpeechStatus = ({SpeechRecognition recognition, String language});

enum VoiceGender { female, male }

/// A voice that works offline, in the phone's language. `gender` is null when
/// nobody has checked what it sounds like.
typedef SpeechVoice = ({
  String id,
  String accent,
  VoiceGender? gender,
  bool isInstalled,
});

enum SpeechFailure implements Exception { unavailable, failed }

enum ListenFailure { silence, permission, language, unavailable, failed }

@immutable
sealed class ListenEvent {
  const new();
}

/// How loud it is, from 0 to 1. The first one means that the microphone is on.
final class SoundLevel extends ListenEvent {
  const new(this.value);

  final double value;

  @override
  bool operator ==(Object other) => other is SoundLevel && value == other.value;

  @override
  int get hashCode => value.hashCode;
}

final class HeardPartial extends ListenEvent {
  const new(this.text);

  final String text;

  @override
  bool operator ==(Object other) => other is HeardPartial && text == other.text;

  @override
  int get hashCode => text.hashCode;
}

final class Heard extends ListenEvent {
  const new(this.text);

  final String text;

  @override
  bool operator ==(Object other) => other is Heard && text == other.text;

  @override
  int get hashCode => text.hashCode;
}

final class ListenFailed extends ListenEvent {
  const new(this.reason);

  final ListenFailure reason;

  @override
  bool operator ==(Object other) =>
      other is ListenFailed && reason == other.reason;

  @override
  int get hashCode => reason.hashCode;
}

@immutable
sealed class SpeakEvent {
  const new();
}

final class Speaking extends SpeakEvent {
  const new(this.start, this.end);

  final int start;
  final int end;

  @override
  bool operator ==(Object other) =>
      other is Speaking && start == other.start && end == other.end;

  @override
  int get hashCode => Object.hash(start, end);
}

final class Spoken extends SpeakEvent {
  const new();
}

final class SpeechFailed extends SpeakEvent {
  const new();
}

abstract interface class SpeechInput {
  Future<SpeechStatus> status();
  Future<SpeechStatus> downloadLanguage();

  /// Starts when subscribed. A newer request closes this stream without a
  /// terminal event.
  Stream<ListenEvent> listen();

  Future<void> finish();
}

abstract interface class SpeechOutput {
  /// Voices of one accent follow each other, the phone's own accent first.
  Future<List<SpeechVoice>> voices();

  /// Returns [voices] once the voice has arrived, or without it after a while.
  Future<List<SpeechVoice>> downloadVoice(String id);

  /// Starts when subscribed. A newer request closes this stream without a
  /// terminal event.
  ///
  /// Uses the automatic voice when [voice] is null or cannot speak.
  Stream<SpeakEvent> speak(String text, {String? voice});
}
