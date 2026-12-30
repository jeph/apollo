import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

enum ChatMessageRole { user, assistant }

/// What the user or the voice said in a Live call before the other spoke.
typedef SpokenTurn = ({bool isUser, String text});

/// A line of a Live call as the chat shows it. `isRequest` is whether it is
/// what Hermes was asked, not only talk with the voice.
typedef SpokenLine = ({bool isUser, bool isRequest, String text});

/// What was said in a call before a message: what Hermes needs to know of it,
/// and what the chat shows.
typedef SpokenBefore = ({List<SpokenTurn> context, List<SpokenLine> lines});

typedef SyncPosition = ({String? conversationCursor, int inboxRevision});

enum OutboxMessageStatus { pending, sending, failed }

enum ChatUnreachableReason { relay, hermes }

enum ActivityStepKind { thought, tool, status }

enum ActivityStepStatus { running, completed, failed }

@immutable
final class const ActivityStep({
  required final String stepId,
  required final ActivityStepKind kind,
  required final ActivityStepStatus status,
  final int? durationMs,
  final String? text,
  final String? toolName,
  final String? arguments,
  final String? result,
  final String? error,
}) with ValueEquality {
  @override
  List<Object?> get fields => [
    stepId,
    kind,
    status,
    durationMs,
    text,
    toolName,
    arguments,
    result,
    error,
  ];

  @override
  String toString() =>
      'ActivityStep(stepId: $stepId, kind: $kind, status: $status, '
      'toolName: $toolName, durationMs: $durationMs)';
}

extension ActivityStepList on List<ActivityStep> {
  List<String> get statuses => [
    for (final step in this)
      if (step.kind == ActivityStepKind.status) ?step.text,
  ];

  List<ActivityStep> get withoutStatuses => [
    for (final step in this)
      if (step.kind != ActivityStepKind.status) step,
  ];
}

@immutable
final class Conversation with ValueEquality {
  new({
    required String id,
    required DateTime updatedAt,
    this.title,
    this.emoji,
    this.latestMessageId,
    this.lastReadMessageId,
    this.latestMessagePreview,
  }) : id = validateConversationId(id),
       updatedAt = updatedAt.toUtc();

  final String id;
  final String? title;
  final String? emoji;
  final int? latestMessageId;
  final int? lastReadMessageId;
  final String? latestMessagePreview;
  final DateTime updatedAt;

  bool get hasUnread =>
      latestMessageId != null &&
      (lastReadMessageId == null || latestMessageId! > lastReadMessageId!);

  @override
  List<Object?> get fields => [
    id,
    title,
    emoji,
    latestMessageId,
    lastReadMessageId,
    latestMessagePreview,
    updatedAt,
  ];

  @override
  String toString() =>
      'Conversation(id: $id, title: $title, emoji: $emoji, '
      'latestMessageId: $latestMessageId, '
      'lastReadMessageId: $lastReadMessageId, updatedAt: $updatedAt)';
}

/// Steps left in storage. Rewriting them changes the [revision].
@immutable
final class const StoredActivity({
  required final String firstStepId,

  /// Leaves out the [statuses], which show without loading the steps.
  required final int stepCount,
  required final int revision,
  final List<String> statuses = const [],
}) with ValueEquality {
  @override
  List<Object?> get fields => [firstStepId, stepCount, revision, statuses];
}

@immutable
final class ChatMessage with ValueEquality {
  new({
    required String conversationId,
    required this.role,
    required this.content,
    required DateTime createdAt,
    List<String> steeringParts = const [],
    List<SpokenLine> spokenLines = const [],
    this.localId,
    this.serverMessageId,
    String? clientMessageId,
    List<ActivityStep> steps = const [],
    this.storedActivity,
    List<ChatAttachment> attachments = const [],
  }) : attachments = List.unmodifiable(attachments),
       steeringParts = steeringParts.isEmpty
           ? const []
           : List.unmodifiable(steeringParts),
       spokenLines = spokenLines.isEmpty
           ? const []
           : List.unmodifiable(spokenLines),
       conversationId = validateConversationId(conversationId),
       clientMessageId = clientMessageId == null
           ? null
           : validateClientMessageId(clientMessageId),
       createdAt = createdAt.toUtc(),
       steps = storedActivity == null
           ? List<ActivityStep>.unmodifiable(steps)
           : null;

  final int? localId;
  final String conversationId;
  final int? serverMessageId;
  final String? clientMessageId;
  final ChatMessageRole role;
  final String content;
  final List<String> steeringParts;

  /// What was said in a Live call before this message and, in the last one of
  /// the call, after it. If it has requests, the chat shows them instead
  /// of [content].
  final List<SpokenLine> spokenLines;
  final DateTime createdAt;
  final List<ChatAttachment> attachments;
  final StoredActivity? storedActivity;

  /// Null when [storedActivity] says what to load.
  final List<ActivityStep>? steps;

  int get stepCount =>
      storedActivity?.stepCount ?? steps!.withoutStatuses.length;

  List<String> get statuses => storedActivity?.statuses ?? steps!.statuses;

  /// Also the first live step while Hermes was working on this message.
  String? get firstStepId =>
      storedActivity?.firstStepId ?? steps?.firstOrNull?.stepId;

  String get identity =>
      serverMessageId == null ? 'local:$localId' : 'server:$serverMessageId';

  bool isSameMessageAs(ChatMessage other) =>
      identity == other.identity ||
      (localId != null && localId == other.localId);

  @override
  List<Object?> get fields => [
    localId,
    conversationId,
    serverMessageId,
    clientMessageId,
    role,
    content,
    steeringParts,
    spokenLines,
    attachments,
    createdAt,
    storedActivity,
    steps,
  ];

  @override
  String toString() =>
      'ChatMessage(localId: $localId, conversationId: $conversationId, '
      'serverMessageId: $serverMessageId, clientMessageId: $clientMessageId, '
      'role: $role, createdAt: $createdAt, steps: $stepCount)';
}

@immutable
final class const MessageWindow({
  final List<ChatMessage> messages = const [],
  final List<IncomingChatMessage> fetched = const [],
  final bool hasOlder = false,
  final bool hasNewer = false,
}) with ValueEquality {
  @override
  List<Object?> get fields => [hasOlder, hasNewer, messages, fetched];

  @override
  String toString() =>
      'MessageWindow(messages: ${messages.length}, hasOlder: $hasOlder, '
      'hasNewer: $hasNewer)';
}

@immutable
final class IncomingChatMessage with ValueEquality {
  new({
    required String conversationId,
    required this.role,
    required this.content,
    required DateTime createdAt,
    List<String> steeringParts = const [],
    List<SpokenLine> spokenLines = const [],
    this.serverMessageId,
    this.clientMessageId,
    List<String> mergedClientMessageIds = const [],
    List<ActivityStep>? steps,
    List<ChatAttachment> attachments = const [],
    this.isUnfinished = false,
  }) : attachments = List.unmodifiable(attachments),
       steeringParts = steeringParts.isEmpty
           ? const []
           : List.unmodifiable(steeringParts),
       spokenLines = spokenLines.isEmpty
           ? const []
           : List.unmodifiable(spokenLines),
       conversationId = validateConversationId(conversationId),
       createdAt = createdAt.toUtc(),
       mergedClientMessageIds = List.unmodifiable(mergedClientMessageIds),
       steps = steps == null ? null : List<ActivityStep>.unmodifiable(steps);

  final String conversationId;
  final int? serverMessageId;
  final String? clientMessageId;
  final ChatMessageRole role;
  final String content;
  final List<String> steeringParts;
  final List<SpokenLine> spokenLines;
  final DateTime createdAt;
  final List<ChatAttachment> attachments;
  final List<ActivityStep>? steps;
  final List<String> mergedClientMessageIds;

  /// The user interrupted or stopped Hermes before it was done.
  final bool isUnfinished;

  /// A status that Hermes sent outside of a turn. It isn't in the history.
  bool get isOnlyStatus =>
      role == ChatMessageRole.assistant &&
      serverMessageId == null &&
      content.isEmpty &&
      attachments.isEmpty;

  /// A Live call in which Hermes was asked nothing, so it doesn't answer.
  bool get isOnlyTalk =>
      role == ChatMessageRole.user &&
      content.isEmpty &&
      attachments.isEmpty &&
      spokenLines.isNotEmpty;

  ChatMessage toMessage() {
    return ChatMessage(
      conversationId: conversationId,
      serverMessageId: serverMessageId,
      clientMessageId: clientMessageId,
      role: role,
      content: content,
      steeringParts: steeringParts,
      spokenLines: spokenLines,
      createdAt: createdAt,
      steps: steps ?? const [],
      attachments: attachments,
    );
  }

  @override
  List<Object?> get fields => [
    isUnfinished,
    mergedClientMessageIds,
    conversationId,
    serverMessageId,
    clientMessageId,
    role,
    content,
    steeringParts,
    spokenLines,
    attachments,
    createdAt,
    steps,
  ];
}

@immutable
final class PendingChatMessage {
  new({
    required this.conversationId,
    required this.clientMessageId,
    required this.text,
    required this.isQueued,
    List<ChatAttachment> attachments = const [],
  }) : attachments = List.unmodifiable(attachments);

  final String conversationId;
  final String clientMessageId;
  final String text;
  final bool isQueued;
  final List<ChatAttachment> attachments;
}

@immutable
final class OutboxMessage({
  required String clientMessageId,
  required String conversationId,
  required String text,
  required DateTime createdAt,
  List<OutgoingAttachment> attachments = const [],
  final int? inboxCardId,

  /// Whether Hermes may try to look at the screen of the device this was asked
  /// on.
  final bool canShowScreen = false,

  /// Whether Hermes may try to operate that device.
  final bool canControlAndroid = false,

  /// Whether the user asked this in a Live call.
  final bool fromLive = false,

  /// Whether the user typed it there instead of saying it.
  final bool wasTyped = false,
  List<SpokenTurn> callContext = const [],
  List<SpokenLine> spokenLines = const [],
  final OutboxMessageStatus status = OutboxMessageStatus.pending,
  final int attemptCount = 0,
}) with ValueEquality {
  this {
    if (inboxCardId case final id? when id <= 0) {
      throw ArgumentError.value(id, 'inboxCardId', 'must be positive');
    }
    if (attemptCount < 0) {
      throw ArgumentError.value(
        attemptCount,
        'attemptCount',
        'must not be negative',
      );
    }
  }

  final String clientMessageId = validateClientMessageId(clientMessageId);
  final String conversationId = validateConversationId(conversationId);
  final String text = validateOutgoingMessageText(
    text,
    attachments: attachments,
  );
  final List<OutgoingAttachment> attachments = List.unmodifiable(attachments);

  /// What was said in the call before it. Only Hermes gets to see this.
  final List<SpokenTurn> callContext = List.unmodifiable(callContext);

  /// What the chat shows of the call up to here.
  final List<SpokenLine> spokenLines = List.unmodifiable(spokenLines);
  final DateTime createdAt = createdAt.toUtc();

  @override
  List<Object?> get fields => [
    clientMessageId,
    conversationId,
    text,
    attachments,
    inboxCardId,
    canShowScreen,
    canControlAndroid,
    fromLive,
    wasTyped,
    callContext,
    spokenLines,
    status,
    attemptCount,
    createdAt,
  ];

  @override
  String toString() =>
      'OutboxMessage(clientMessageId: $clientMessageId, '
      'conversationId: $conversationId, inboxCardId: $inboxCardId, '
      'canShowScreen: $canShowScreen, canControlAndroid: $canControlAndroid, '
      'fromLive: $fromLive, wasTyped: $wasTyped, status: $status, '
      'attemptCount: $attemptCount)';
}

typedef FailedTurnState = ({String? error});

@immutable
sealed class const ChatTimelineEntry() with ValueEquality {
  DateTime get createdAt;

  String get stableKey;
}

@immutable
final class const PersistedMessageEntry(final ChatMessage message)
    extends ChatTimelineEntry {
  @override
  DateTime get createdAt => message.createdAt;

  @override
  String get stableKey => switch (message.clientMessageId) {
    final id? => 'msg:client:$id',
    null => 'msg:${message.identity}',
  };

  @override
  List<Object?> get fields => [message];
}

@immutable
final class const OutboxMessageEntry(final OutboxMessage outboxMessage)
    extends ChatTimelineEntry {
  @override
  DateTime get createdAt => outboxMessage.createdAt;

  @override
  String get stableKey => 'outbox:${outboxMessage.clientMessageId}';

  @override
  List<Object?> get fields => [outboxMessage];
}

List<ChatTimelineEntry> mergeConversationTimeline({
  required List<ChatMessage> messages,
  required List<OutboxMessage> outbox,
}) {
  final persistedClientIds = <String>{
    for (final message in messages)
      if (message.clientMessageId != null) message.clientMessageId!,
  };
  final entries = <ChatTimelineEntry>[
    for (final message in messages) PersistedMessageEntry(message),
    for (final pending in outbox)
      if (!persistedClientIds.contains(pending.clientMessageId))
        OutboxMessageEntry(pending),
  ];
  return List<ChatTimelineEntry>.unmodifiable(entries);
}
