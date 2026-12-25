import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/quick_look.dart';
import 'package:apollo/live/domain/spoken_signal.dart';
import 'package:apollo/live/domain/voice_event.dart';
import 'package:apollo/phone_control/domain/phone_bridge.dart';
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
abstract interface class LiveChat {
  /// The chat only exists once something was handed over in it.
  String get conversationId;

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
sealed class LiveChatEvent {
  const new();
}

final class NewsArrived extends LiveChatEvent {
  const new(this.news);

  final News news;

  @override
  bool operator ==(Object other) => other is NewsArrived && news == other.news;

  @override
  int get hashCode => news.hashCode;

  @override
  String toString() => 'NewsArrived(${news.id}, ${news.kind})';
}

/// The user answered it in the chat, or it is no longer true.
final class NewsWithdrawn extends LiveChatEvent {
  const new(this.newsId);

  final String newsId;

  @override
  bool operator ==(Object other) =>
      other is NewsWithdrawn && newsId == other.newsId;

  @override
  int get hashCode => newsId.hashCode;

  @override
  String toString() => 'NewsWithdrawn($newsId)';
}

/// For the voice to know, but not to bring up by itself.
final class ProgressNoted extends LiveChatEvent {
  const new(this.text);

  final String text;

  @override
  bool operator ==(Object other) =>
      other is ProgressNoted && text == other.text;

  @override
  int get hashCode => text.hashCode;

  @override
  String toString() => 'ProgressNoted($text)';
}

/// Comes after the news about the request.
final class RequestFinished extends LiveChatEvent {
  const new(this.requestId);

  final String requestId;

  @override
  bool operator ==(Object other) =>
      other is RequestFinished && requestId == other.requestId;

  @override
  int get hashCode => requestId.hashCode;

  @override
  String toString() => 'RequestFinished($requestId)';
}

/// Null also while there is no connection to answer it over.
final class ApprovalChanged extends LiveChatEvent {
  const new(this.approval);

  final LiveApproval? approval;

  @override
  bool operator ==(Object other) =>
      other is ApprovalChanged && approval == other.approval;

  @override
  int get hashCode => approval.hashCode;

  @override
  String toString() => 'ApprovalChanged(${approval?.promptId})';
}

/// The user said that Hermes should stop, which it may take a while to do.
final class StopAsked extends LiveChatEvent {
  const new();
}

/// The voice has asked the user to show the screen.
final class ScreenNeeded extends LiveChatEvent {
  const new(this.question);

  /// Has to go to [LiveChat.handOver]. Null when the voice hands it over by
  /// itself or has done so before.
  final String? question;

  @override
  bool operator ==(Object other) =>
      other is ScreenNeeded && question == other.question;

  @override
  int get hashCode => question.hashCode;

  @override
  String toString() => 'ScreenNeeded($question)';
}

/// The user said that they no longer want to share the screen.
final class ScreenLeft extends LiveChatEvent {
  const new();
}

/// The spoken request Hermes may see the screen and control the phone for. Null
/// once Hermes is done, was asked to stop, or can't be reached, and while it
/// works on something else.
final class PhoneTaskChanged extends LiveChatEvent {
  const new(this.task);

  final PhoneTask? task;

  @override
  bool operator ==(Object other) =>
      other is PhoneTaskChanged && task == other.task;

  @override
  int get hashCode => task.hashCode;

  @override
  String toString() => 'PhoneTaskChanged(${task?.id})';
}
