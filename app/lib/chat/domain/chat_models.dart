import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/shared/collections/list_equality.dart';
import 'package:meta/meta.dart';

enum ChatMessageRole { user, assistant }

/// What the user or the voice said in a Live call before the other spoke.
typedef SpokenTurn = ({bool isUser, String text});

/// A line of a Live call as the chat shows it. `isRequest` is whether it is
/// what Hermes was asked, not only talk with the voice.
typedef SpokenLine = ({bool isUser, bool isRequest, String text});

typedef SyncPosition = ({String? conversationCursor, int inboxRevision});

enum OutboxMessageStatus { pending, sending, failed }

enum ChatUnreachableReason { relay, hermes }

enum ActivityStepKind { thought, tool }

enum ActivityStepStatus { running, completed, failed }

@immutable
final class ActivityStep {
  new({
    required this.stepId,
    required this.kind,
    required this.status,
    required DateTime timestamp,
    this.durationMs,
    this.text,
    this.toolName,
    this.arguments,
    this.result,
    this.error,
  }) : timestamp = timestamp.toUtc();

  final String stepId;
  final ActivityStepKind kind;
  final ActivityStepStatus status;
  final DateTime timestamp;
  final int? durationMs;
  final String? text;
  final String? toolName;
  final String? arguments;
  final String? result;
  final String? error;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ActivityStep &&
            other.stepId == stepId &&
            other.kind == kind &&
            other.status == status &&
            other.timestamp == timestamp &&
            other.durationMs == durationMs &&
            other.text == text &&
            other.toolName == toolName &&
            other.arguments == arguments &&
            other.result == result &&
            other.error == error);
  }

  @override
  int get hashCode => Object.hash(
    stepId,
    kind,
    status,
    timestamp,
    durationMs,
    text,
    toolName,
    arguments,
    result,
    error,
  );

  @override
  String toString() =>
      'ActivityStep(stepId: $stepId, kind: $kind, status: $status, '
      'toolName: $toolName, durationMs: $durationMs)';
}

@immutable
final class Conversation {
  new({
    required String id,
    required DateTime createdAt,
    required DateTime updatedAt,
    this.title,
    this.emoji,
    this.latestMessageId,
    this.lastReadMessageId,
    this.latestMessagePreview,
  }) : id = validateConversationId(id),
       createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc();

  final String id;
  final String? title;
  final String? emoji;
  final int? latestMessageId;
  final int? lastReadMessageId;
  final String? latestMessagePreview;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get hasUnread =>
      latestMessageId != null &&
      (lastReadMessageId == null || latestMessageId! > lastReadMessageId!);

  Conversation copyWith({
    String? title,
    bool clearTitle = false,
    String? emoji,
    bool clearEmoji = false,
    int? latestMessageId,
    bool clearLatestMessageId = false,
    int? lastReadMessageId,
    bool clearLastReadMessageId = false,
    String? latestMessagePreview,
    bool clearLatestMessagePreview = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Conversation(
      id: id,
      title: clearTitle ? null : (title ?? this.title),
      emoji: clearEmoji ? null : (emoji ?? this.emoji),
      latestMessageId: clearLatestMessageId
          ? null
          : (latestMessageId ?? this.latestMessageId),
      lastReadMessageId: clearLastReadMessageId
          ? null
          : (lastReadMessageId ?? this.lastReadMessageId),
      latestMessagePreview: clearLatestMessagePreview
          ? null
          : (latestMessagePreview ?? this.latestMessagePreview),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is Conversation &&
            other.id == id &&
            other.title == title &&
            other.emoji == emoji &&
            other.latestMessageId == latestMessageId &&
            other.lastReadMessageId == lastReadMessageId &&
            other.latestMessagePreview == latestMessagePreview &&
            other.createdAt == createdAt &&
            other.updatedAt == updatedAt);
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    emoji,
    latestMessageId,
    lastReadMessageId,
    latestMessagePreview,
    createdAt,
    updatedAt,
  );

  @override
  String toString() =>
      'Conversation(id: $id, title: $title, emoji: $emoji, '
      'latestMessageId: $latestMessageId, '
      'lastReadMessageId: $lastReadMessageId, updatedAt: $updatedAt)';
}

/// Steps left in storage. Rewriting them changes the revision.
typedef StoredActivity = ({int stepCount, int revision});

@immutable
final class ChatMessage {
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
           : null {
    if (localId == null && serverMessageId == null) {
      throw ArgumentError('A message needs a localId or a serverMessageId');
    }
  }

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

  int get stepCount => storedActivity?.stepCount ?? steps!.length;

  String get identity =>
      serverMessageId == null ? 'local:$localId' : 'server:$serverMessageId';

  bool isSameMessageAs(ChatMessage other) =>
      identity == other.identity ||
      (localId != null && localId == other.localId);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is ChatMessage &&
        other.localId == localId &&
        other.conversationId == conversationId &&
        other.serverMessageId == serverMessageId &&
        other.clientMessageId == clientMessageId &&
        other.role == role &&
        other.content == content &&
        listsEqual(steeringParts, other.steeringParts) &&
        listsEqual(spokenLines, other.spokenLines) &&
        listsEqual(attachments, other.attachments) &&
        other.createdAt == createdAt &&
        other.storedActivity == storedActivity &&
        listsEqual(other.steps, steps);
  }

  @override
  int get hashCode => Object.hash(
    localId,
    conversationId,
    serverMessageId,
    clientMessageId,
    role,
    content,
    Object.hashAll(steeringParts),
    Object.hashAll(spokenLines),
    createdAt,
    Object.hashAll(attachments),
    storedActivity,
    steps == null ? null : Object.hashAll(steps!),
  );

  @override
  String toString() =>
      'ChatMessage(localId: $localId, conversationId: $conversationId, '
      'serverMessageId: $serverMessageId, clientMessageId: $clientMessageId, '
      'role: $role, createdAt: $createdAt, steps: $stepCount)';
}

@immutable
final class MessageWindow {
  const new({
    this.messages = const [],
    this.fetched = const [],
    this.hasOlder = false,
    this.hasNewer = false,
  });

  final List<ChatMessage> messages;
  final List<IncomingChatMessage> fetched;
  final bool hasOlder;
  final bool hasNewer;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is MessageWindow &&
            other.hasOlder == hasOlder &&
            other.hasNewer == hasNewer &&
            listsEqual(other.messages, messages) &&
            listsEqual(other.fetched, fetched));
  }

  @override
  int get hashCode => Object.hash(
    hasOlder,
    hasNewer,
    Object.hashAll(messages),
    Object.hashAll(fetched),
  );

  @override
  String toString() =>
      'MessageWindow(messages: ${messages.length}, hasOlder: $hasOlder, '
      'hasNewer: $hasNewer)';
}

@immutable
final class IncomingChatMessage {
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

  ChatMessage toMessage({int? localId}) {
    return ChatMessage(
      localId: localId,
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

  IncomingChatMessage withSteps(List<ActivityStep>? nextSteps) {
    return IncomingChatMessage(
      conversationId: conversationId,
      serverMessageId: serverMessageId,
      clientMessageId: clientMessageId,
      role: role,
      content: content,
      createdAt: createdAt,
      steps: nextSteps,
      mergedClientMessageIds: mergedClientMessageIds,
      steeringParts: steeringParts,
      spokenLines: spokenLines,
      attachments: attachments,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is IncomingChatMessage &&
        listsEqual(mergedClientMessageIds, other.mergedClientMessageIds) &&
        other.conversationId == conversationId &&
        other.serverMessageId == serverMessageId &&
        other.clientMessageId == clientMessageId &&
        other.role == role &&
        other.content == content &&
        listsEqual(steeringParts, other.steeringParts) &&
        listsEqual(spokenLines, other.spokenLines) &&
        listsEqual(attachments, other.attachments) &&
        other.createdAt == createdAt &&
        listsEqual(other.steps, steps);
  }

  @override
  int get hashCode => Object.hash(
    conversationId,
    serverMessageId,
    clientMessageId,
    role,
    content,
    Object.hashAll(steeringParts),
    Object.hashAll(spokenLines),
    createdAt,
    Object.hashAll(attachments),
    steps == null ? null : Object.hashAll(steps!),
    Object.hashAll(mergedClientMessageIds),
  );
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
final class OutboxMessage {
  new({
    required String clientMessageId,
    required String conversationId,
    required String text,
    required DateTime createdAt,
    required DateTime updatedAt,
    List<OutgoingAttachment> attachments = const [],
    this.inboxCardId,
    this.canShowScreen = false,
    this.canControlPhone = false,
    this.fromLive = false,
    List<SpokenTurn> callContext = const [],
    List<SpokenLine> spokenLines = const [],
    this.status = OutboxMessageStatus.pending,
    this.attemptCount = 0,
    this.errorMessage,
  }) : clientMessageId = validateClientMessageId(clientMessageId),
       conversationId = validateConversationId(conversationId),
       text = validateOutgoingMessageText(text, attachments: attachments),
       attachments = List.unmodifiable(attachments),
       callContext = List.unmodifiable(callContext),
       spokenLines = List.unmodifiable(spokenLines),
       createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc() {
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

  final String clientMessageId;
  final String conversationId;
  final String text;
  final List<OutgoingAttachment> attachments;
  final int? inboxCardId;

  /// Whether Hermes may try to look at the screen of the phone this was asked
  /// on.
  final bool canShowScreen;

  /// Whether Hermes may try to operate that phone.
  final bool canControlPhone;

  /// Whether the user said this in a Live call.
  final bool fromLive;

  /// What was said in the call before it. Only Hermes gets to see this.
  final List<SpokenTurn> callContext;

  /// What the chat shows of the call up to here.
  final List<SpokenLine> spokenLines;
  final OutboxMessageStatus status;
  final int attemptCount;
  final String? errorMessage;
  final DateTime createdAt;
  final DateTime updatedAt;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is OutboxMessage &&
            other.clientMessageId == clientMessageId &&
            other.conversationId == conversationId &&
            other.text == text &&
            listsEqual(attachments, other.attachments) &&
            other.inboxCardId == inboxCardId &&
            other.canShowScreen == canShowScreen &&
            other.canControlPhone == canControlPhone &&
            other.fromLive == fromLive &&
            listsEqual(callContext, other.callContext) &&
            listsEqual(spokenLines, other.spokenLines) &&
            other.status == status &&
            other.attemptCount == attemptCount &&
            other.errorMessage == errorMessage &&
            other.createdAt == createdAt &&
            other.updatedAt == updatedAt);
  }

  @override
  int get hashCode => Object.hash(
    clientMessageId,
    conversationId,
    text,
    Object.hashAll(attachments),
    inboxCardId,
    canShowScreen,
    canControlPhone,
    fromLive,
    Object.hashAll(callContext),
    Object.hashAll(spokenLines),
    status,
    attemptCount,
    errorMessage,
    createdAt,
    updatedAt,
  );

  @override
  String toString() =>
      'OutboxMessage(clientMessageId: $clientMessageId, '
      'conversationId: $conversationId, inboxCardId: $inboxCardId, '
      'canShowScreen: $canShowScreen, canControlPhone: $canControlPhone, '
      'fromLive: $fromLive, status: $status, '
      'attemptCount: $attemptCount, errorMessage: $errorMessage)';
}

@immutable
final class StreamingDraft {
  new({
    required this.conversationId,
    required this.text,
    required DateTime updatedAt,
  }) : updatedAt = updatedAt.toUtc();

  final String conversationId;
  final String text;
  final DateTime updatedAt;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is StreamingDraft &&
            other.conversationId == conversationId &&
            other.text == text &&
            other.updatedAt == updatedAt);
  }

  @override
  int get hashCode => Object.hash(conversationId, text, updatedAt);

  @override
  String toString() =>
      'StreamingDraft(conversationId: $conversationId, '
      'length: ${text.length}, updatedAt: $updatedAt)';
}

@immutable
final class FailedTurnState {
  new({
    required this.conversationId,
    required DateTime failedAt,
    this.clientMessageId,
    this.error,
  }) : failedAt = failedAt.toUtc();

  final String conversationId;
  final DateTime failedAt;
  final String? clientMessageId;
  final String? error;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is FailedTurnState &&
            other.conversationId == conversationId &&
            other.failedAt == failedAt &&
            other.clientMessageId == clientMessageId &&
            other.error == error);
  }

  @override
  int get hashCode =>
      Object.hash(conversationId, failedAt, clientMessageId, error);

  @override
  String toString() =>
      'FailedTurnState(conversationId: $conversationId, '
      'failedAt: $failedAt, clientMessageId: $clientMessageId, '
      'error: $error)';
}

@immutable
sealed class ChatTimelineEntry {
  const new();

  DateTime get createdAt;

  String get stableKey;
}

@immutable
final class PersistedMessageEntry extends ChatTimelineEntry {
  const new(this.message);

  final ChatMessage message;

  @override
  DateTime get createdAt => message.createdAt;

  @override
  String get stableKey => switch (message.clientMessageId) {
    final id? => 'msg:client:$id',
    null => 'msg:${message.identity}',
  };

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is PersistedMessageEntry && other.message == message);
  }

  @override
  int get hashCode => message.hashCode;
}

@immutable
final class OutboxMessageEntry extends ChatTimelineEntry {
  const new(this.outboxMessage);

  final OutboxMessage outboxMessage;

  @override
  DateTime get createdAt => outboxMessage.createdAt;

  @override
  String get stableKey => 'outbox:${outboxMessage.clientMessageId}';

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is OutboxMessageEntry && other.outboxMessage == outboxMessage);
  }

  @override
  int get hashCode => outboxMessage.hashCode;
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
