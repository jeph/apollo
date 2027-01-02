import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/shared/value_equality.dart';
import 'package:flutter/foundation.dart';

/// A button beside the bubble during a Live call. It only shows an icon, and a
/// screen reader says its label. The icon is the one of what is on now.
typedef CallButton = ({BubbleGesture gesture, String label, bool isOn});

/// The first one gets closest to the bubble. Unmuting also takes the sound back
/// from something else, so a call on hold counts as muted.
List<CallButton> callButtons({required bool isChatOn, required bool isMuted}) =>
    [
      (
        gesture: BubbleGesture.toggleChat,
        label: isChatOn ? 'Turn chat off' : 'Chat',
        isOn: isChatOn,
      ),
      (
        gesture: BubbleGesture.toggleMute,
        label: isMuted ? 'Unmute' : 'Mute',
        isOn: isMuted,
      ),
      (gesture: BubbleGesture.hangUp, label: 'Hang up', isOn: false),
    ];

/// What a tap on the bubble does during a call, for screen readers.
String callTapLabel({required bool isChatOn}) =>
    isChatOn ? 'Open chat' : 'Show or hide buttons';

/// What dropping the bubble on the X does during a call, for screen readers.
const callDropLabel = 'Hang up and remove bubble';

/// What a screen reader says of the bubble during a call, after the agent's
/// name.
String callDescription(BubbleLook live) => [
  'Live',
  ?switch (live.look) {
    LiveLook.resting => null,
    LiveLook.listening => 'listening',
    LiveLook.talking => 'talking',
    LiveLook.resultNext => 'has a result',
  },
  if (live.isMuted) 'muted',
  if (live.isOnHold) 'on hold',
  if (live.isHermesWorking) 'Hermes is working',
].join(', ');

/// What is beside the bubble during a call, where Flutter draws it.
@immutable
sealed class const BesideBubble();

final class const ButtonsBesideBubble(final List<CallButton> buttons)
    extends BesideBubble
    with ValueEquality {
  @override
  List<Object?> get fields => [buttons];
}

final class const QuestionBesideBubble(final LiveApproval approval)
    extends BesideBubble
    with ValueEquality {
  @override
  List<Object?> get fields => [approval];
}

/// `bubble` is how far down the bubble's middle is in the window for its side.
/// `showings` counts how often that window came up.
typedef BubbleSide = ({
  BesideBubble? content,
  int showings,
  bool isBubbleOnRight,
  double bubble,
});
