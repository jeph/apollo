import 'package:apollo/live/domain/call_end.dart';
import 'package:meta/meta.dart';

enum LiveLook { resting, listening, talking, resultNext, muted }

/// `isHermesWorking` is the droplet that circles the bubble in any look but
/// [LiveLook.resultNext], where the droplet falls in. It keeps circling for a
/// result that has to wait for that look.
typedef BubbleLook = ({LiveLook look, bool isHermesWorking});

@immutable
sealed class LiveState {
  const new();

  BubbleLook get bubble => (look: LiveLook.resting, isHermesWorking: false);
}

final class LiveIdle extends LiveState {
  const new({this.isMuted = false});

  /// Whether the call starts muted.
  final bool isMuted;

  @override
  BubbleLook get bubble =>
      isMuted ? (look: LiveLook.muted, isHermesWorking: false) : super.bubble;

  @override
  bool operator ==(Object other) =>
      other is LiveIdle && isMuted == other.isMuted;

  @override
  int get hashCode => isMuted.hashCode;
}

enum LivePhase { starting, listening, talking }

final class LiveOngoing extends LiveState {
  const new({
    this.phase = LivePhase.starting,
    this.isUserSpeaking = false,
    this.isMuted = false,
    this.isOnHold = false,
    this.openRequests = 0,
    this.isResultNext = false,
  });

  final LivePhase phase;
  final bool isUserSpeaking;

  /// The user's own choice, which outlasts [isOnHold].
  final bool isMuted;

  /// Something else, such as a phone call, has the phone's sound.
  final bool isOnHold;
  final int openRequests;
  final bool isResultNext;

  bool get hearsUser => !isMuted && !isOnHold;

  bool get isQuiet =>
      phase == LivePhase.listening &&
      !isOnHold &&
      (isMuted || !isUserSpeaking) &&
      openRequests == 0 &&
      !isResultNext;

  @override
  BubbleLook get bubble {
    final look = _look;
    return (
      look: look,
      isHermesWorking:
          look != LiveLook.resultNext && (openRequests > 0 || isResultNext),
    );
  }

  LiveLook get _look {
    if (!hearsUser) return LiveLook.muted;
    if (phase == LivePhase.talking) return LiveLook.talking;
    if (isResultNext) return LiveLook.resultNext;
    if (phase == LivePhase.listening) return LiveLook.listening;
    return LiveLook.resting;
  }

  LiveOngoing copyWith({
    LivePhase? phase,
    bool? isUserSpeaking,
    bool? isMuted,
    bool? isOnHold,
    int? openRequests,
    bool? isResultNext,
  }) => LiveOngoing(
    phase: phase ?? this.phase,
    isUserSpeaking: isUserSpeaking ?? this.isUserSpeaking,
    isMuted: isMuted ?? this.isMuted,
    isOnHold: isOnHold ?? this.isOnHold,
    openRequests: openRequests ?? this.openRequests,
    isResultNext: isResultNext ?? this.isResultNext,
  );

  @override
  bool operator ==(Object other) =>
      other is LiveOngoing &&
      phase == other.phase &&
      isUserSpeaking == other.isUserSpeaking &&
      isMuted == other.isMuted &&
      isOnHold == other.isOnHold &&
      openRequests == other.openRequests &&
      isResultNext == other.isResultNext;

  @override
  int get hashCode => Object.hash(
    phase,
    isUserSpeaking,
    isMuted,
    isOnHold,
    openRequests,
    isResultNext,
  );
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
