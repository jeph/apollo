import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/quick_look.dart';
import 'package:apollo/live/domain/spoken_signal.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:apollo/phone_control/domain/phone_bridge.dart';
import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

/// What the user allows Hermes on this phone at the moment.
typedef PhoneAccess = ({bool canShowScreen, bool canControlPhone});

/// The approval that waits in the chat of the call.
typedef LiveApproval = ({
  String promptId,
  ChatApprovalPrompt prompt,

  /// While an answer is on its way, there is nothing to tap.
  bool isSubmitting,
  String? error,
});

/// Tries to answer from the shared screen, before Hermes is asked.
/// `needsScreen` is whether the voice has asked the user to show it for that.
typedef LookFirst = Future<LookAnswer> Function(
  String question, {
  required bool needsScreen,
});

/// Takes what the user asks for in one call into the chat, and brings back what
/// Hermes does there.
abstract interface class LiveChat() {
  /// A new chat only exists once something was handed over in it or the call
  /// is saved.
  String get conversationId;

  /// Completes some time after [close], with whether a call in which Hermes was
  /// asked nothing is in the chat now. False for any other call.
  Future<bool> get isSavedAlone;

  /// For a single listener. Holds back what happens before that.
  Stream<LiveChatEvent> get events;

  /// Takes everything the call reports, in order. Hermes needs what was said
  /// before a request to understand it. When the voice answers the user with
  /// exactly the phrase of a [SpokenSignal], that is for the app: the chat
  /// stops Hermes, or emits [ScreenNeeded] or [ScreenLeft].
  ///
  /// [isTellingNews] is whether the voice is telling news right now. It no
  /// longer is once the user cut it off. [screen] is null while the user
  /// neither shares the screen nor is asked to.
  void hear(
    VoiceEvent event, {
    required bool isTellingNews,
    required ScreenInCall? screen,
  });

  /// For every [RequestHandedOver], right after it went to [hear].
  ///
  /// Every request gets one [RequestFinished] at some point, also when Hermes
  /// fails or never receives it.
  ///
  /// [access] is what the user allows now, as for a message from the assistant.
  /// It only tells Hermes what to expect: it can use the phone while
  /// [PhoneTaskChanged] says so.
  ///
  /// Waits for the voice's next words, for up to 1.5 seconds or until it has
  /// finished a [SpokenSignal]. What isn't an answer to a question from Hermes
  /// goes to [lookFirst]. Then returns the ID of the message in the chat, or
  /// null when Hermes doesn't get one.
  Future<String?> handOver({
    required String requestId,
    required String text,
    required PhoneAccess access,
    required LookFirst lookFirst,
  });

  /// Does nothing when that approval no longer waits.
  Future<void> answerApproval(String promptId, String choice);

  /// Told news counts as read in the chat.
  void report(NewsReport report);

  /// Still sends what was handed over before.
  Future<void> close();
}

@immutable
sealed class const LiveChatEvent();

final class const NewsArrived(final News news)
    extends LiveChatEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [news];

  @override
  String toString() => 'NewsArrived(${news.id}, ${news.kind})';
}

/// The user answered it in the chat, or it is no longer true.
final class const NewsWithdrawn(final String newsId)
    extends LiveChatEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [newsId];

  @override
  String toString() => 'NewsWithdrawn($newsId)';
}

/// For the voice to know, but not to bring up by itself.
final class const ProgressNoted(final String text)
    extends LiveChatEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [text];

  @override
  String toString() => 'ProgressNoted($text)';
}

/// The user typed a request in the chat of the call. One [RequestFinished]
/// follows with this ID.
final class const RequestTyped({
  required final String messageId,
  required final String text,
}) extends LiveChatEvent with ValueEquality {
  @override
  List<Object?> get fields => [messageId, text];

  @override
  String toString() => 'RequestTyped($messageId)';
}

/// What was said in the call that isn't in the chat, or not yet. Grows while
/// somebody talks.
final class const TalkChanged(final List<SpokenLine> lines)
    extends LiveChatEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [lines];

  @override
  String toString() => 'TalkChanged(${lines.length} lines)';
}

/// Comes after the news about the request.
final class const RequestFinished(final String requestId)
    extends LiveChatEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [requestId];

  @override
  String toString() => 'RequestFinished($requestId)';
}

/// Null also while there is no connection to answer it over.
final class const ApprovalChanged(final LiveApproval? approval)
    extends LiveChatEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [approval];

  @override
  String toString() => 'ApprovalChanged(${approval?.promptId})';
}

/// The user said that Hermes should stop, which it may take a while to do.
final class const StopAsked() extends LiveChatEvent;

/// The voice has asked the user to show the screen.
final class const ScreenNeeded(
  /// Has to go to [LiveChat.handOver]. Null when the voice hands it over by
  /// itself or has done so before.
  final String? question,
) extends LiveChatEvent with ValueEquality {
  @override
  List<Object?> get fields => [question];

  @override
  String toString() => 'ScreenNeeded($question)';
}

/// The user said that they no longer want to share the screen.
final class const ScreenLeft() extends LiveChatEvent;

/// The spoken request Hermes may see the screen and control the phone for. Null
/// once Hermes is done, was asked to stop, or can't be reached, and while it
/// works on something else.
final class const PhoneTaskChanged(final PhoneTask? task)
    extends LiveChatEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [task];

  @override
  String toString() => 'PhoneTaskChanged(${task?.id})';
}
