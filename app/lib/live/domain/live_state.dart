import 'package:apollo/live/domain/call_end.dart';
import 'package:meta/meta.dart';

enum LiveLook { listening, talking, working, resultNext, muted }

@immutable
sealed class LiveState {
  const new();

  /// Null while the bubble has nothing to show and rests.
  LiveLook? get look => null;
}

final class LiveIdle extends LiveState {
  const new();
}

enum LivePhase { starting, listening, talking }

final class LiveOngoing extends LiveState {
  const new({
    this.phase = LivePhase.starting,
    this.isUserSpeaking = false,
    this.isMuted = false,
    this.openRequests = 0,
    this.isResultNext = false,
  });

  final LivePhase phase;
  final bool isUserSpeaking;
  final bool isMuted;
  final int openRequests;
  final bool isResultNext;

  bool get isQuiet =>
      phase == LivePhase.listening &&
      (isMuted || !isUserSpeaking) &&
      openRequests == 0 &&
      !isResultNext;

  @override
  LiveLook? get look {
    if (isMuted) return LiveLook.muted;
    if (phase == LivePhase.talking) return LiveLook.talking;
    if (isResultNext) return LiveLook.resultNext;
    if (openRequests > 0) return LiveLook.working;
    if (phase == LivePhase.listening) return LiveLook.listening;
    return null;
  }

  LiveOngoing copyWith({
    LivePhase? phase,
    bool? isUserSpeaking,
    bool? isMuted,
    int? openRequests,
    bool? isResultNext,
  }) => LiveOngoing(
    phase: phase ?? this.phase,
    isUserSpeaking: isUserSpeaking ?? this.isUserSpeaking,
    isMuted: isMuted ?? this.isMuted,
    openRequests: openRequests ?? this.openRequests,
    isResultNext: isResultNext ?? this.isResultNext,
  );

  @override
  bool operator ==(Object other) =>
      other is LiveOngoing &&
      phase == other.phase &&
      isUserSpeaking == other.isUserSpeaking &&
      isMuted == other.isMuted &&
      openRequests == other.openRequests &&
      isResultNext == other.isResultNext;

  @override
  int get hashCode =>
      Object.hash(phase, isUserSpeaking, isMuted, openRequests, isResultNext);
}

final class LiveEnded extends LiveState {
  const new(this.reason);

  final CallEnd reason;

  @override
  bool operator ==(Object other) =>
      other is LiveEnded && reason == other.reason;

  @override
  int get hashCode => reason.hashCode;
}
