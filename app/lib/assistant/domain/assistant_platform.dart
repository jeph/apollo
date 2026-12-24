import 'dart:typed_data';

import 'package:apollo/live/domain/live_state.dart';
import 'package:meta/meta.dart';

enum AssistantMood { resting, listening, working, speaking }

typedef AssistantState = ({
  bool supported,
  bool selected,
  bool screenAccess,
  bool microphone,
  bool open,
});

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

abstract interface class AssistantPlatform {
  /// Listen before calling [state], which can report an earlier opening here.
  Stream<AssistantEvent> get events;

  Future<AssistantState> state();
  Future<AssistantState> openAssistantSettings();
  Future<AssistantState> requestScreenAccess();
  Future<AssistantState> requestMicrophone();

  /// [live] is null outside a Live call. During one, the bubble at the edge of
  /// the screen shows it instead of [mood] and news.
  Future<void> render({
    required AssistantMood mood,
    required bool dark,
    required String? title,
    required OrbPlace? seat,
    required BubbleLook? live,
  });

  /// Starts the opening of the sheet.
  Future<AssistantEntrance> enter();

  /// Shows the sheet and takes Android's own bubble away. Call it when the
  /// sheet has drawn its bubble at the place [enter] reported.
  Future<void> takeOver();
  Future<void> close();
  Future<void> openApp();

  /// Works only while the sheet is open. Android closes the sheet when it opens
  /// the link. The result is false when no app can.
  Future<bool> openLink(Uri uri);

  /// Works while the sheet is open or the bubble floats over another app.
  Future<ScreenCapture> capture();
}
