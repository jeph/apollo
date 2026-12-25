import 'dart:typed_data';

import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/assistant/domain/bubble_approval.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/screen_sharing.dart';
import 'package:meta/meta.dart';

enum AssistantMood { resting, working }

typedef AssistantState = ({
  bool selected,
  bool screenAccess,
  bool microphone,
  bool open,
});

/// What came of asking for the microphone. Android no longer asks once it is
/// [blocked], and only its settings can change that.
enum MicrophonePermission { granted, denied, blocked }

/// Where a bubble is on the screen, in physical pixels.
typedef OrbPlace = ({double centerX, double centerY, double diameter});

/// The texture Android draws the living bubble into, and where the bubble is
/// waiting to fly in from, if it is on the screen.
typedef AssistantEntrance = ({int bubble, OrbPlace? from});

const int maxScreenCaptureBytes = 1024 * 1024;

typedef ScreenCapture = ({Uint8List image, String? app});

/// What Hermes gets to see, which is a picture, a list of elements or both.
typedef SharedScreen = ({Uint8List? image, String? app, String? elements});

enum ScreenCaptureFailure implements Exception {
  closed,
  denied,
  blocked,
  failed,
}

enum AssistantFailure implements Exception { unavailable, failed }

@immutable
sealed class AssistantEvent {
  const new();
}

final class AssistantOpened extends AssistantEvent {
  const new({required this.resume, this.conversationId});

  final bool resume;

  /// The chat to resume, `inboxConversationId` for the Inbox, or null for the
  /// chat the sheet showed last.
  final String? conversationId;

  @override
  bool operator ==(Object other) =>
      other is AssistantOpened &&
      resume == other.resume &&
      conversationId == other.conversationId;

  @override
  int get hashCode => Object.hash(resume, conversationId);
}

/// The assistant gesture was used while Apollo itself was in front.
final class AssistantRequestedInApp extends AssistantEvent {
  const new();
}

final class AssistantClosed extends AssistantEvent {
  const new();
}

final class AssistantDismissed extends AssistantEvent {
  const new();
}

/// What the user did with the bubble during a Live call, by touch or with
/// TalkBack.
enum BubbleGesture {
  /// Comes at once, also when a [doubleTap] follows.
  tap,

  /// The second of two quick taps. Its first one was already a [tap].
  /// TalkBack and the approval beside the bubble report it without one.
  doubleTap,

  /// Dropped on the X, at the edge of the screen or in the sheet. The bubble is
  /// already gone. Render a look without a call once the microphone is free,
  /// which then leads to [AssistantDismissed].
  drop,

  /// Chosen after holding the bubble, or with TalkBack.
  shareScreen,
  stopSharing,
}

final class BubbleTouched extends AssistantEvent {
  const new(this.gesture);

  final BubbleGesture gesture;

  @override
  bool operator ==(Object other) =>
      other is BubbleTouched && gesture == other.gesture;

  @override
  int get hashCode => gesture.hashCode;
}

/// The user tapped a choice of the approval beside the bubble. It may no longer
/// be the one that waits, so check [promptId] before answering.
final class ApprovalAnswered extends AssistantEvent {
  const new({required this.promptId, required this.choice});

  final String promptId;
  final String choice;

  @override
  bool operator ==(Object other) =>
      other is ApprovalAnswered &&
      promptId == other.promptId &&
      choice == other.choice;

  @override
  int get hashCode => Object.hash(promptId, choice);
}

abstract interface class AssistantPlatform {
  /// Listen before calling [state], which can report an earlier opening here.
  Stream<AssistantEvent> get events;

  Future<AssistantState> state();
  Future<AssistantState> openAssistantSettings();
  Future<AssistantState> requestScreenAccess();
  Future<MicrophonePermission> requestMicrophone();

  /// Whether the bubble may float over other apps.
  Future<bool> canShowBubble();

  /// Leads to Android's setting for the bubble, unless it is allowed already.
  /// Whether it is allowed afterwards.
  Future<bool> requestBubble();

  /// Shows what Android allows Apollo, which closes the sheet.
  Future<void> openAppSettings();

  /// The bubble's cards follow [appearance] while the sheet is closed.
  ///
  /// Without a [title] or a [live] look, the bubble leaves with the sheet
  /// unless the user wants to keep it. Without a [live] look, it also leaves
  /// once Apollo is opened, until the sheet opens again.
  ///
  /// [live] is null outside a Live call. During one, the bubble at the edge of
  /// the screen shows it instead of [mood] and news, and [approval] beside it.
  /// An approval that can't be shown whole or safely can only be denied there.
  /// A tap on its "Open chat" is a [BubbleGesture.doubleTap].
  ///
  /// [sharing] is null while the call can't share the screen. Otherwise holding
  /// the bubble offers to start or stop it.
  Future<void> render({
    required AssistantMood mood,
    required AppearanceMode appearance,
    required bool coversNavigationBar,
    required String? title,
    required OrbPlace? seat,
    required BubbleLook? live,
    required BubbleApproval? approval,
    required ScreenSharing? sharing,
  });

  /// How loud the user is in a Live call, from 0 to 1. The bubble moves with it
  /// while it listens.
  Future<void> showLoudness(double loudness);

  /// Starts the opening of the sheet.
  Future<AssistantEntrance> enter();

  /// Shows the sheet and takes Android's own bubble away. Call it when the
  /// sheet has drawn its bubble at the place [enter] reported.
  Future<void> takeOver();

  /// Where the bubble is on its way to its seat, and at last there. Android
  /// stretches it along the way and lets it wobble when it lands.
  Future<void> showFlight(OrbPlace place);
  Future<void> close();

  /// Closes the sheet as [close] does, but no bubble stays, as after dropping
  /// it on the X. [AssistantClosed] comes first and then what the X leads to.
  Future<void> dismiss();

  /// Opens the sheet with the last chat, as a tap on the bubble does outside a
  /// Live call. Keep the Live look until [AssistantOpened], because Android may
  /// stop Flutter when nothing is left for it to show.
  Future<void> openSheet();
  Future<void> openApp();

  /// Works only while the sheet is open. Android closes the sheet when it opens
  /// the link. The result is false when no app can.
  Future<bool> openLink(Uri uri);

  /// Works while the sheet is open or the bubble floats over another app.
  Future<ScreenCapture> capture();
}
