import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

enum LiveLook { resting, listening, talking, resultNext }

/// `isHermesWorking` is the droplet that circles the bubble in any look but
/// [LiveLook.resultNext], where the droplet falls in. It keeps circling for a
/// result that has to wait for that look. `isMuted` goes with any look in which
/// the call doesn't have to hear the user.
typedef BubbleLook = ({LiveLook look, bool isMuted, bool isHermesWorking});

@immutable
sealed class const LiveState() {
  BubbleLook get bubble =>
      (look: LiveLook.resting, isMuted: false, isHermesWorking: false);
}

final class const LiveIdle({
  /// Whether the call starts muted.
  final bool isMuted = false,
}) extends LiveState with ValueEquality {
  @override
  BubbleLook get bubble =>
      (look: LiveLook.resting, isMuted: isMuted, isHermesWorking: false);

  @override
  List<Object?> get fields => [isMuted];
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
}) extends LiveState with ValueEquality {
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
      isMuted: !hearsUser,
      isHermesWorking:
          look != LiveLook.resultNext && (openRequests > 0 || isResultNext),
    );
  }

  LiveLook get _look {
    if (isOnHold) return LiveLook.resting;
    if (phase == LivePhase.talking) return LiveLook.talking;
    if (isMuted) return LiveLook.resting;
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
  List<Object?> get fields => [
    phase,
    isUserSpeaking,
    isMuted,
    isOnHold,
    openRequests,
    isResultNext,
  ];
}

final class const LiveEnded(final CallEnd reason)
    extends LiveState
    with ValueEquality {
  @override
  List<Object?> get fields => [reason];
}
