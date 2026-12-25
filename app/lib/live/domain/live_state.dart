import 'package:apollo/live/domain/call_end.dart';
import 'package:meta/meta.dart';

enum LiveLook { resting, listening, talking, resultNext, muted }

/// `isHermesWorking` is the droplet that circles the bubble in any look but
/// [LiveLook.resultNext], where the droplet falls in. It keeps circling for a
/// result that has to wait for that look.
typedef BubbleLook = ({LiveLook look, bool isHermesWorking});

@immutable
sealed class const LiveState() {
  BubbleLook get bubble => (look: LiveLook.resting, isHermesWorking: false);
}

final class const LiveIdle({
  /// Whether the call starts muted.
  final bool isMuted = false,
}) extends LiveState {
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

final class const LiveOngoing({
  final LivePhase phase = LivePhase.starting,
  final bool isUserSpeaking = false,

  /// The user's own choice, which outlasts [isOnHold].
  final bool isMuted = false,

  /// Something else, such as a phone call, has the phone's sound.
  final bool isOnHold = false,
  final int openRequests = 0,
  final bool isResultNext = false,
}) extends LiveState {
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

final class const LiveEnded(final CallEnd reason) extends LiveState {
  @override
  bool operator ==(Object other) =>
      other is LiveEnded && reason == other.reason;

  @override
  int get hashCode => reason.hashCode;
}
