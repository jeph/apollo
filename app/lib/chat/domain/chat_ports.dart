import 'dart:typed_data';

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:apollo/shared/collections/list_equality.dart';
import 'package:meta/meta.dart';

enum ChatTurnStatus { started, finished, stopped, failed }

enum ChatGatewayConnectionState { disconnected, connecting, connected }

extension type const ChatNetwork(int interfaceMask) {
  static const unknown = ChatNetwork(-1);
  static const offline = ChatNetwork(0);
}

abstract interface class ChatConnectivity {
  Future<ChatNetwork> check();
  Stream<ChatNetwork> get changes;
}

enum ChatConversationTitleSource { derived, llm, user }

enum ChatConversationAction { created, updated, deleted }

@immutable
final class ChatConnectionSnapshot {
  new({
    required this.state,
    this.unreachableReason,
    DateTime? disconnectedSince,
    this.detail,
  }) : disconnectedSince = disconnectedSince?.toUtc(),
       canStartLive = false;

  const new initial()
    : state = ChatGatewayConnectionState.disconnected,
      unreachableReason = null,
      disconnectedSince = null,
      detail = null,
      canStartLive = false;

  const new connected({this.canStartLive = false})
    : state = ChatGatewayConnectionState.connected,
      unreachableReason = null,
      disconnectedSince = null,
      detail = null;

  final ChatGatewayConnectionState state;
  final ChatUnreachableReason? unreachableReason;
  final DateTime? disconnectedSince;
  final String? detail;

  /// Whether Hermes can start a Live call. Never without a connection.
  final bool canStartLive;

  bool get isConnected => state == ChatGatewayConnectionState.connected;

  bool get isUnreachable => !isConnected && unreachableReason != null;

  /// Whether Apollo is not connected and wants to be.
  bool get isInterrupted =>
      isUnreachable || state == ChatGatewayConnectionState.connecting;

  /// Whether it is known that connecting doesn't work. A connection that was
  /// only lost may be back in a moment.
  bool get hasFailed => isUnreachable && detail != null;

  bool get isRelayUnreachable =>
      isUnreachable && unreachableReason == ChatUnreachableReason.relay;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatConnectionSnapshot &&
            other.state == state &&
            other.unreachableReason == unreachableReason &&
            other.disconnectedSince == disconnectedSince &&
            other.detail == detail &&
            other.canStartLive == canStartLive);
  }

  @override
  int get hashCode => Object.hash(
    state,
    unreachableReason,
    disconnectedSince,
    detail,
    canStartLive,
  );

  @override
  String toString() =>
      'ChatConnectionSnapshot(state: $state, '
      'unreachableReason: $unreachableReason, '
      'disconnectedSince: $disconnectedSince, detail: $detail, '
      'canStartLive: $canStartLive)';
}

@immutable
final class ChatReconnectPolicy {
  const new({
    this.initialDelay = defaultInitialReconnectDelay,
    this.maxDelay = defaultMaxReconnectDelay,
  });

  final Duration initialDelay;
  final Duration maxDelay;

  Duration delayForAttempt(int attempt, {required bool foreground}) {
    if (attempt <= 1) {
      return initialDelay;
    }
    var delayMs = initialDelay.inMilliseconds;
    final maxMs =
        (foreground ? maxDelay : backgroundMaxReconnectDelay).inMilliseconds;
    for (var i = 1; i < attempt && delayMs < maxMs; i++) {
      delayMs *= 2;
    }
    return Duration(milliseconds: delayMs > maxMs ? maxMs : delayMs);
  }
}

abstract interface class ChatTimerHandle {
  void cancel();
}

abstract interface class ChatDelayScheduler {
  ChatTimerHandle schedule(Duration delay, void Function() callback);
}

@immutable
final class ChatGatewayTarget {
  new({
    required this.relayUri,
    required this.mailboxId,
    required this.deviceId,
    required this.deviceSecret,
    required this.pluginPublicKey,
    this.relayPassword,
  }) {
    if (mailboxId.trim().isEmpty) {
      throw ArgumentError.value(mailboxId, 'mailboxId', 'must not be empty');
    }
    if (deviceId.trim().isEmpty) {
      throw ArgumentError.value(deviceId, 'deviceId', 'must not be empty');
    }
  }

  final Uri relayUri;
  final String mailboxId;
  final String deviceId;
  final Uint8List deviceSecret;
  final Uint8List pluginPublicKey;
  final String? relayPassword;
}

@immutable
final class ChatSendReceipt {
  new({
    required String conversationId,
    required String clientMessageId,
    required this.deduplicated,
    this.pending = false,
    List<ChatAttachment> attachments = const [],
  }) : attachments = List.unmodifiable(attachments),
       conversationId = validateConversationId(conversationId),
       clientMessageId = validateClientMessageId(clientMessageId);

  final String conversationId;
  final String clientMessageId;
  final bool deduplicated;
  final bool pending;
  final List<ChatAttachment> attachments;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatSendReceipt &&
            other.conversationId == conversationId &&
            other.clientMessageId == clientMessageId &&
            other.deduplicated == deduplicated &&
            other.pending == pending &&
            listsEqual(attachments, other.attachments));
  }

  @override
  int get hashCode => Object.hash(
    conversationId,
    clientMessageId,
    deduplicated,
    pending,
    Object.hashAll(attachments),
  );
}

@immutable
final class ChatStopReceipt {
  new({required String conversationId, required this.stopped})
    : conversationId = validateConversationId(conversationId);

  final String conversationId;
  final bool stopped;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatStopReceipt &&
            other.conversationId == conversationId &&
            other.stopped == stopped);
  }

  @override
  int get hashCode => Object.hash(conversationId, stopped);
}

@immutable
final class ChatConversationSummary {
  new({
    required this.conversationId,
    required DateTime createdAt,
    required DateTime updatedAt,
    this.title,
    this.emoji,
    this.titleSource,
    this.latestMessageId,
    this.lastReadMessageId,
    this.latestMessagePreview,
  }) : createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc();

  final String conversationId;
  final String? title;
  final String? emoji;
  final ChatConversationTitleSource? titleSource;
  final int? latestMessageId;
  final int? lastReadMessageId;
  final String? latestMessagePreview;
  final DateTime createdAt;
  final DateTime updatedAt;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatConversationSummary &&
            other.conversationId == conversationId &&
            other.title == title &&
            other.emoji == emoji &&
            other.titleSource == titleSource &&
            other.latestMessageId == latestMessageId &&
            other.lastReadMessageId == lastReadMessageId &&
            other.latestMessagePreview == latestMessagePreview &&
            other.createdAt == createdAt &&
            other.updatedAt == updatedAt);
  }

  @override
  int get hashCode => Object.hash(
    conversationId,
    title,
    emoji,
    titleSource,
    latestMessageId,
    lastReadMessageId,
    latestMessagePreview,
    createdAt,
    updatedAt,
  );
}

@immutable
final class ChatRenameReceipt {
  new({
    required String conversationId,
    required this.title,
    required this.titleSource,
  }) : conversationId = validateConversationId(conversationId);

  final String conversationId;
  final String title;
  final ChatConversationTitleSource titleSource;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatRenameReceipt &&
            other.conversationId == conversationId &&
            other.title == title &&
            other.titleSource == titleSource);
  }

  @override
  int get hashCode => Object.hash(conversationId, title, titleSource);
}

@immutable
final class ChatDeleteReceipt {
  new({required String conversationId, required this.deleted})
    : conversationId = validateConversationId(conversationId);

  final String conversationId;
  final bool deleted;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatDeleteReceipt &&
            other.conversationId == conversationId &&
            other.deleted == deleted);
  }

  @override
  int get hashCode => Object.hash(conversationId, deleted);
}

@immutable
final class ChatHistoryPage {
  new({
    required String conversationId,
    required List<IncomingChatMessage> messages,
    required this.hasMore,
    required this.unchanged,
    required this.fingerprint,
  }) : conversationId = validateConversationId(conversationId),
       messages = List<IncomingChatMessage>.unmodifiable(messages);

  final String conversationId;
  final List<IncomingChatMessage> messages;
  final bool hasMore;
  final bool unchanged;
  final String fingerprint;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatHistoryPage &&
            other.conversationId == conversationId &&
            other.hasMore == hasMore &&
            other.unchanged == unchanged &&
            other.fingerprint == fingerprint &&
            listsEqual(other.messages, messages));
  }

  @override
  int get hashCode => Object.hash(
    conversationId,
    Object.hashAll(messages),
    hasMore,
    unchanged,
    fingerprint,
  );
}

@immutable
final class ConversationHistoryState {
  const new({
    this.oldestVerifiedServerMessageId,
    this.hasMoreOlder = true,
    this.isLoadingOlder = false,
    this.hasVerifiedNewestPage = false,
  });

  final int? oldestVerifiedServerMessageId;
  final bool hasMoreOlder;
  final bool isLoadingOlder;
  final bool hasVerifiedNewestPage;

  ConversationHistoryState copyWith({
    int? oldestVerifiedServerMessageId,
    bool clearOldestVerifiedServerMessageId = false,
    bool? hasMoreOlder,
    bool? isLoadingOlder,
    bool? hasVerifiedNewestPage,
  }) {
    return ConversationHistoryState(
      oldestVerifiedServerMessageId: clearOldestVerifiedServerMessageId
          ? null
          : (oldestVerifiedServerMessageId ??
                this.oldestVerifiedServerMessageId),
      hasMoreOlder: hasMoreOlder ?? this.hasMoreOlder,
      isLoadingOlder: isLoadingOlder ?? this.isLoadingOlder,
      hasVerifiedNewestPage:
          hasVerifiedNewestPage ?? this.hasVerifiedNewestPage,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ConversationHistoryState &&
            other.oldestVerifiedServerMessageId ==
                oldestVerifiedServerMessageId &&
            other.hasMoreOlder == hasMoreOlder &&
            other.isLoadingOlder == isLoadingOlder &&
            other.hasVerifiedNewestPage == hasVerifiedNewestPage);
  }

  @override
  int get hashCode => Object.hash(
    oldestVerifiedServerMessageId,
    hasMoreOlder,
    isLoadingOlder,
    hasVerifiedNewestPage,
  );
}

@immutable
sealed class ChatGatewayEvent {
  const new({this.eventId});

  final String? eventId;
}

/// Hermes may have sent more that never arrived.
@immutable
final class ChatConnectionLostEvent extends ChatGatewayEvent {
  const new();
}

@immutable
final class ChatPendingMessageEvent extends ChatGatewayEvent {
  const new(this.message, {this.removed = false});

  final PendingChatMessage message;
  final bool removed;
}

@immutable
final class ChatInboxEvent extends ChatGatewayEvent {
  const new({required this.card, super.eventId});

  final InboxCard card;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ChatInboxEvent &&
          other.eventId == eventId &&
          other.card == card);

  @override
  int get hashCode => Object.hash(card, eventId);
}

@immutable
final class ChatTurnEvent extends ChatGatewayEvent {
  new({
    required this.conversationId,
    required this.status,
    required DateTime timestamp,
    this.clientMessageId,
    this.error,
    super.eventId,
  }) : timestamp = timestamp.toUtc();

  final String conversationId;
  final ChatTurnStatus status;
  final DateTime timestamp;
  final String? clientMessageId;
  final String? error;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatTurnEvent &&
            other.eventId == eventId &&
            other.conversationId == conversationId &&
            other.status == status &&
            other.timestamp == timestamp &&
            other.clientMessageId == clientMessageId &&
            other.error == error);
  }

  @override
  int get hashCode => Object.hash(
    conversationId,
    status,
    timestamp,
    clientMessageId,
    error,
    eventId,
  );
}

@immutable
final class ChatIncomingMessageEvent extends ChatGatewayEvent {
  const new(this.message, {super.eventId});

  final IncomingChatMessage message;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatIncomingMessageEvent &&
            other.eventId == eventId &&
            other.message == message);
  }

  @override
  int get hashCode => Object.hash(message, eventId);
}

/// Something was said in a Live call after the message, without a new one.
@immutable
final class ChatSpokenLinesEvent extends ChatGatewayEvent {
  const new({
    required this.conversationId,
    required this.messageId,
    required this.lines,
  });

  final String conversationId;
  final int messageId;
  final List<SpokenLine> lines;

  @override
  bool operator ==(Object other) =>
      other is ChatSpokenLinesEvent &&
      other.conversationId == conversationId &&
      other.messageId == messageId &&
      listsEqual(lines, other.lines);

  @override
  int get hashCode =>
      Object.hash(conversationId, messageId, Object.hashAll(lines));
}

@immutable
final class ChatDeltaEvent extends ChatGatewayEvent {
  new({
    required this.conversationId,
    required this.delta,
    required DateTime timestamp,
    this.reset = false,
  }) : timestamp = timestamp.toUtc();

  final String conversationId;
  final String delta;
  final DateTime timestamp;
  final bool reset;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatDeltaEvent &&
            other.conversationId == conversationId &&
            other.delta == delta &&
            other.timestamp == timestamp &&
            other.reset == reset);
  }

  @override
  int get hashCode => Object.hash(conversationId, delta, timestamp, reset);
}

@immutable
final class ChatStepEvent extends ChatGatewayEvent {
  const new({required this.conversationId, required this.step});

  final String conversationId;
  final ActivityStep step;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatStepEvent &&
            other.conversationId == conversationId &&
            other.step == step);
  }

  @override
  int get hashCode => Object.hash(conversationId, step);
}

@immutable
final class ChatStepDeltaEvent extends ChatGatewayEvent {
  const new({
    required this.conversationId,
    required this.stepId,
    required this.delta,
  });

  final String conversationId;
  final String stepId;
  final String delta;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatStepDeltaEvent &&
            other.conversationId == conversationId &&
            other.stepId == stepId &&
            other.delta == delta);
  }

  @override
  int get hashCode => Object.hash(conversationId, stepId, delta);
}

@immutable
final class ChatConversationReadEvent extends ChatGatewayEvent {
  const new({required this.conversationId, required this.throughId});

  final String conversationId;
  final int throughId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ChatConversationReadEvent &&
          other.conversationId == conversationId &&
          other.throughId == throughId);

  @override
  int get hashCode => Object.hash(conversationId, throughId);
}

@immutable
final class ChatConversationEvent extends ChatGatewayEvent {
  new({
    required this.conversationId,
    required this.action,
    required DateTime timestamp,
    this.title,
    this.emoji,
    this.titleSource,
    this.latestMessageId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : timestamp = timestamp.toUtc(),
       createdAt = createdAt?.toUtc(),
       updatedAt = updatedAt?.toUtc();

  final String conversationId;
  final ChatConversationAction action;
  final DateTime timestamp;
  final String? title;
  final String? emoji;
  final ChatConversationTitleSource? titleSource;
  final int? latestMessageId;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isEmojiOnly =>
      action == ChatConversationAction.updated &&
      emoji != null &&
      title == null &&
      latestMessageId == null &&
      createdAt == null &&
      updatedAt == null;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatConversationEvent &&
            other.conversationId == conversationId &&
            other.action == action &&
            other.timestamp == timestamp &&
            other.title == title &&
            other.emoji == emoji &&
            other.titleSource == titleSource &&
            other.latestMessageId == latestMessageId &&
            other.createdAt == createdAt &&
            other.updatedAt == updatedAt);
  }

  @override
  int get hashCode => Object.hash(
    conversationId,
    action,
    timestamp,
    title,
    emoji,
    titleSource,
    latestMessageId,
    createdAt,
    updatedAt,
  );
}

@immutable
final class ChatPromptEvent extends ChatGatewayEvent {
  const new(this.prompt, {super.eventId});

  final ChatActivePrompt prompt;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatPromptEvent &&
            other.eventId == eventId &&
            other.prompt == prompt);
  }

  @override
  int get hashCode => Object.hash(prompt, eventId);
}

@immutable
final class ChatPromptClosedEvent extends ChatGatewayEvent {
  new({
    required this.promptId,
    required this.conversationId,
    required this.kind,
    required this.reason,
    required DateTime timestamp,
  }) : timestamp = timestamp.toUtc();

  final String promptId;
  final String conversationId;
  final ChatPromptKind kind;
  final ChatPromptCloseReason reason;
  final DateTime timestamp;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatPromptClosedEvent &&
            other.promptId == promptId &&
            other.conversationId == conversationId &&
            other.kind == kind &&
            other.reason == reason &&
            other.timestamp == timestamp);
  }

  @override
  int get hashCode =>
      Object.hash(promptId, conversationId, kind, reason, timestamp);
}

/// Something Hermes wants from the phone and waits for.
sealed class ChatPhoneRequestEvent extends ChatGatewayEvent {
  const new({required this.requestId, required this.conversationId});

  final String requestId;
  final String conversationId;
}

@immutable
final class ChatScreenRequestEvent extends ChatPhoneRequestEvent {
  const new({
    required super.requestId,
    required super.conversationId,
    this.picture = true,
    this.elements = false,
  });

  final bool picture;
  final bool elements;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ChatScreenRequestEvent &&
          other.requestId == requestId &&
          other.conversationId == conversationId &&
          other.picture == picture &&
          other.elements == elements);

  @override
  int get hashCode => Object.hash(requestId, conversationId, picture, elements);
}

final class ChatPhoneActionEvent extends ChatPhoneRequestEvent {
  const new({
    required super.requestId,
    required super.conversationId,
    required this.action,
  });

  /// Null when Apollo can't tell what to do.
  final PhoneAction? action;
}

abstract interface class PhoneAnswers {
  Future<bool> shareScreen(String requestId, SharedScreen screen);

  Future<bool> refuseScreen(String requestId, ScreenCaptureFailure reason);

  Future<bool> reportPhoneAction(String requestId, PhoneActionResult result);

  Future<bool> reportPhoneFailure(
    String requestId,
    PhoneControlFailure failure,
  );
}

/// The requests come in after everything Hermes sent before them has had its
/// effect on the chats.
abstract interface class PhoneRequests implements PhoneAnswers {
  Stream<ChatPhoneRequestEvent> get phoneRequests;

  /// Fires when Hermes gave up on every request it made so far.
  Stream<void> get connectionLosses;
}

abstract interface class PushChannel {
  Future<bool> beginPush({required String fid, required String requestId});

  Future<void> confirmPush({
    required String fid,
    required String requestId,
    required String challenge,
  });

  Future<void> clearPush();
}

abstract interface class ChatGatewayClient implements PhoneAnswers {
  void setAwaitingReply({required bool awaiting});

  /// Closes the connection within seconds if Hermes can no longer be reached.
  void checkConnection();

  void setVisibility({
    required String? conversationId,
    required Set<String> previews,
    String? screenConversationId,
    bool canControlPhone = false,
    String? tellingConversationId,
  });

  Stream<ChatGatewayEvent> get events;

  Stream<ChatGatewayConnectionState> get connectionStates;

  ChatGatewayConnectionState get connectionState;

  /// Whether the connected Hermes can start a Live call.
  bool get canStartLive;

  Future<void> connect(ChatGatewayTarget target, {SyncPosition? syncFrom});

  PushChannel? pushChannel({
    required String mailboxId,
    required String deviceId,
  });

  Future<ChatSendReceipt> sendMessage({
    required String conversationId,
    required String clientMessageId,
    required String text,
    int? inboxCardId,
    List<OutgoingAttachment> attachments = const [],
    bool canShowScreen = false,
    bool canControlPhone = false,
    bool fromLive = false,
    List<SpokenTurn> callContext = const [],
    List<SpokenLine> spokenLines = const [],
    bool resumeUpload = false,
  });

  /// Adds to the newest message of the chat. False when there is none.
  Future<bool> addSpokenLines({
    required String conversationId,
    required List<SpokenLine> lines,
  });

  Future<String> downloadAttachment(
    ChatAttachment attachment, {
    required int offset,
    required Future<void> Function(Uint8List) write,
  });

  Future<void> readInbox({required int throughId});

  Future<void> readConversation({
    required String conversationId,
    required int throughId,
  });

  /// What the voice was to tell gets its notification after all when it stayed
  /// unread.
  Future<void> acknowledge({required String eventId, bool isSeen = true});

  Future<bool> cancelQueued({
    required String conversationId,
    required String clientMessageId,
  });

  Future<ChatStopReceipt> stopTurn({required String conversationId});

  Future<ChatRespondReceipt> respondToPrompt({
    required String promptId,
    required String conversationId,
    String? choice,
    List<String>? choices,
    String? provider,
    String? text,
    bool skip = false,
    bool cancel = false,
  });

  Future<ChatSyncSnapshot> sync({
    int inboxRevision = 0,
    String? conversationCursor,
    List<String> knownPromptIds = const [],
    int? continuation,
  });

  Future<List<SlashCommand>> fetchCommands();

  Future<ChatRenameReceipt> renameConversation({
    required String conversationId,
    required String title,
  });

  Future<ChatDeleteReceipt> deleteConversation({
    required String conversationId,
  });

  Future<ChatHistoryPage> fetchHistory({
    required String conversationId,
    int? afterId,
    int? beforeId,
    int? limit,
    String? fingerprint,
  });

  Future<MessageMatchPage> searchMessages(String query, {int? beforeId});

  Future<void> disconnect();
}

abstract interface class ChatIdGenerator {
  String nextConversationId();

  String nextClientMessageId();
}

abstract interface class ChatClock {
  DateTime now();
}
