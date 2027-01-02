import 'dart:typed_data';

import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/assistant/domain/assistant_system.dart';
import 'package:apollo/live/domain/live_chat.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

enum AssistantMood { resting, working }

/// `selected` is whether the assistant gesture opens Apollo. It always is where
/// the system has no default assistant.
typedef AssistantState = ({bool selected, bool screenAccess, bool microphone});

/// What came of asking for the microphone. The system no longer asks once it is
/// [blocked], and only its settings can change that.
enum MicrophonePermission { granted, denied, blocked }

/// Where a bubble is in the view that has the sheet, in physical pixels.
typedef OrbPlace = ({double centerX, double centerY, double diameter});

/// A part of the view that has the app, in physical pixels.
typedef ViewPart = ({double left, double top, double right, double bottom});

/// The texture with the living bubble, unless the app draws that itself. And
/// where the bubble is waiting to fly in from, if it is on the screen.
typedef AssistantEntrance = ({int? bubble, OrbPlace? from});

/// What the platform shows of the assistant.
///
/// The bubble's cards follow `appearance` while the sheet is closed. With
/// `reachesBottomEdge`, the sheet fills the lower edge of the screen, also
/// behind what the system shows there, instead of floating above it.
///
/// Unless there is a `live` look or the user wants to keep it, the bubble only
/// stays after the sheet with a `title` and `keepsBubble`. Hermes can finish
/// its work in that chat without the bubble.
///
/// `live` is null outside a Live call. During one, the bubble at the edge of
/// the screen shows it instead of `mood` and news, and `approval` beside it. An
/// approval that can't be shown whole or safely can only be denied there. A tap
/// on its "Open chat" is a [BubbleGesture.openChat]. With `isChatOn`, a tap on
/// the bubble opens the sheet instead of its buttons.
typedef AssistantFrame = ({
  AssistantMood mood,
  AppearanceMode appearance,
  bool reachesBottomEdge,
  String? title,
  bool keepsBubble,
  OrbPlace? seat,
  BubbleLook? live,
  bool isChatOn,
  LiveApproval? approval,
});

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

enum AssistantFailure implements Exception { failed }

@immutable
sealed class const AssistantEvent();

final class const AssistantOpened({
  required final bool resume,

  /// The bubble wasn't on the screen, so a new chat opens.
  final bool startsOver = false,

  /// The chat to open, `inboxConversationId` for the Inbox, or null for what
  /// the sheet showed last.
  final String? conversationId,

  /// Apollo itself is in front and shows the sheet over its own page.
  final bool isInApp = false,
}) extends AssistantEvent with ValueEquality {
  @override
  List<Object?> get fields => [resume, startsOver, conversationId, isInApp];
}

/// The sheet is about to close, and the platform draws the bubble at [bubble]
/// again. The sheet's own has to stay right there, however the sheet moves, and
/// then go away with [BubbleHandover.giveBack], unless another
/// [AssistantOpened] comes first. Never happens without a [BubbleHandover].
final class const AssistantLeaving(final OrbPlace bubble)
    extends AssistantEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [bubble];
}

final class const AssistantClosed() extends AssistantEvent;

/// The user removed the bubble. What was typed goes on without it, so render
/// a look without a title only once that is done.
final class const AssistantDismissed() extends AssistantEvent;

/// What the user chose at the bubble during a Live call, by hand or with a
/// screen reader.
enum BubbleGesture {
  toggleMute,

  /// Chosen in the approval beside the bubble, or with a screen reader.
  openChat,
  toggleChat,

  /// Chosen beside the bubble, which stays after the call.
  hangUp,

  /// Dropped on the X, at the edge of the screen or in the sheet. The bubble is
  /// already gone. Render a look without a call once the microphone is free,
  /// which then leads to [AssistantDismissed].
  drop,
}

final class const BubbleTouched(final BubbleGesture gesture)
    extends AssistantEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [gesture];
}

/// The user tapped a choice of the approval beside the bubble. It may no longer
/// be the one that waits, so check [promptId] before answering.
final class const ApprovalAnswered({
  required final String promptId,
  required final String choice,
}) extends AssistantEvent with ValueEquality {
  @override
  List<Object?> get fields => [promptId, choice];
}

/// How loud both sides of a Live call are, from 0 to 1.
typedef CallLoudness = ({double user, double voice});

/// Moves the bubble that the platform draws on the screen into the sheet and
/// out again, without a flicker or a second one.
abstract interface class BubbleHandover() {
  /// Starts the opening of the sheet.
  Future<AssistantEntrance> enter();

  /// Shows the sheet and takes the platform's own bubble away. Call it when the
  /// sheet has drawn its bubble at the place [enter] reported.
  Future<void> takeOver();

  /// Where the bubble is on its way to its seat, and at last there. The
  /// platform stretches it along the way and lets it wobble when it lands. It
  /// [isLanded] in the last call, and then only moves with the sheet.
  Future<void> showFlight(OrbPlace place, {required bool isLanded});

  /// Closes the sheet after [AssistantLeaving]. Call it when the sheet has
  /// drawn itself without its bubble. The platform waits half a second at most.
  Future<void> giveBack();
}

/// Keeps the bubble off what the user needs in Apollo itself.
abstract interface class BubbleRoom() {
  /// The bubble moves away from all [parts] while Apollo is in front.
  Future<void> keepFree(List<ViewPart> parts);
}

abstract interface class AssistantPlatform() {
  AssistantSystem get system;

  /// Null where the platform draws no bubble into the sheet, which then opens
  /// and closes without one.
  BubbleHandover? get handover;

  /// Null where the bubble doesn't float over Apollo's own pages.
  BubbleRoom? get room;

  /// Listen before calling [state], which can report an earlier opening here.
  Stream<AssistantEvent> get events;

  Future<AssistantState> state();

  /// Leads to where the user chooses the default assistant, in a [system] that
  /// has one.
  Future<AssistantState> openAssistantSettings();
  Future<AssistantState> requestScreenAccess();
  Future<MicrophonePermission> requestMicrophone();

  /// Whether the bubble may float over other apps.
  Future<bool> canShowBubble();

  /// Leads to the system's setting for the bubble, unless it is allowed
  /// already. Whether it is allowed afterwards.
  Future<bool> requestBubble();

  /// Shows where the system lets Apollo use the microphone, which closes the
  /// sheet.
  Future<void> openMicrophoneSettings();

  /// Shows where the system lets Apollo see the screen. The sheet stays open.
  Future<void> openScreenSettings();

  /// Shows where the system lets Pilot use the device. The sheet stays open.
  Future<void> openControlSettings();

  Future<void> render(AssistantFrame frame);

  /// The bubble's light follows the user and its shape follows the voice.
  Future<void> showLoudness(CallLoudness loudness);

  /// The user touched the bubble in the sheet, which wakes it.
  Future<void> touchBubble();
  Future<void> close();

  /// Closes the sheet as [close] does, but no bubble stays, as after dropping
  /// it on the X. [AssistantClosed] comes first and then what the X leads to.
  Future<void> dismiss();

  /// Opens the sheet as a tap on the bubble does outside a Live call. When a
  /// call ends with it, keep the Live look until [AssistantOpened], because the
  /// system may stop Flutter when nothing is left for it to show.
  Future<void> openSheet();
  Future<void> openApp();

  /// Shows a short text over whatever is open.
  Future<void> showMessage(String text);

  /// Works only while the sheet is open, which closes when the link opens. The
  /// result is false when no app can open it.
  Future<bool> openLink(Uri uri);

  /// Works while the sheet is open or the bubble floats over another app.
  Future<ScreenCapture> capture();
}
