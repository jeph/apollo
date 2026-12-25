import 'dart:typed_data';

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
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

enum ChatConversationAction { created, updated, deleted }

@immutable
final class ChatConnectionSnapshot {
  new({
    required this.state,
    this.unreachableReason,
    DateTime? disconnectedSince,
    this.detail,
  }) : disconnectedSince = disconnectedSince?.toUtc();

  const new initial()
    : state = ChatGatewayConnectionState.disconnected,
      unreachableReason = null,
      disconnectedSince = null,
      detail = null;

  const new connected()
    : state = ChatGatewayConnectionState.connected,
      unreachableReason = null,
      disconnectedSince = null,
      detail = null;

  final ChatGatewayConnectionState state;
  final ChatUnreachableReason? unreachableReason;
  final DateTime? disconnectedSince;
  final String? detail;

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
            other.detail == detail);
  }

  @override
  int get hashCode =>
      Object.hash(state, unreachableReason, disconnectedSince, detail);

  @override
  String toString() =>
      'ChatConnectionSnapshot(state: $state, '
      'unreachableReason: $unreachableReason, '
      'disconnectedSince: $disconnectedSince, detail: $detail)';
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
    required this.deduplicated,
    this.pending = false,
    List<ChatAttachment> attachments = const [],
  }) : attachments = List.unmodifiable(attachments);

  final bool deduplicated;
  final bool pending;
  final List<ChatAttachment> attachments;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatSendReceipt &&
            other.deduplicated == deduplicated &&
            other.pending == pending &&
            listsEqual(attachments, other.attachments));
  }

  @override
  int get hashCode =>
      Object.hash(deduplicated, pending, Object.hashAll(attachments));
}

@immutable
final class ChatConversationSummary {
  new({
    required this.conversationId,
    required DateTime createdAt,
    required DateTime updatedAt,
    this.title,
    this.emoji,
    this.latestMessageId,
    this.lastReadMessageId,
    this.latestMessagePreview,
  }) : createdAt = createdAt.toUtc(),
       updatedAt = updatedAt.toUtc();

  final String conversationId;
  final String? title;
  final String? emoji;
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
    latestMessageId,
    lastReadMessageId,
    latestMessagePreview,
    createdAt,
    updatedAt,
  );
}

@immutable
final class ChatHistoryPage {
  new({
    required List<IncomingChatMessage> messages,
    required this.hasMore,
    required this.unchanged,
  }) : messages = List<IncomingChatMessage>.unmodifiable(messages);

  final List<IncomingChatMessage> messages;
  final bool hasMore;
  final bool unchanged;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatHistoryPage &&
            other.hasMore == hasMore &&
            other.unchanged == unchanged &&
            listsEqual(other.messages, messages));
  }

  @override
  int get hashCode => Object.hash(Object.hashAll(messages), hasMore, unchanged);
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
    bool? isLoadingOlder,
    bool? hasVerifiedNewestPage,
  }) {
    return ConversationHistoryState(
      oldestVerifiedServerMessageId: oldestVerifiedServerMessageId,
      hasMoreOlder: hasMoreOlder,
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
  const new({
    required this.conversationId,
    required this.delta,
    this.reset = false,
  });

  final String conversationId;
  final String delta;
  final bool reset;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatDeltaEvent &&
            other.conversationId == conversationId &&
            other.delta == delta &&
            other.reset == reset);
  }

  @override
  int get hashCode => Object.hash(conversationId, delta, reset);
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
  const new(this.promptId);

  final String promptId;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChatPromptClosedEvent && other.promptId == promptId);
  }

  @override
  int get hashCode => promptId.hashCode;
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
  });

  final bool picture;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ChatScreenRequestEvent &&
          other.requestId == requestId &&
          other.conversationId == conversationId &&
          other.picture == picture);

  @override
  int get hashCode => Object.hash(requestId, conversationId, picture);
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

  /// Adds to the newest message of the chat, if there is one.
  Future<void> addSpokenLines({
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

  Future<bool> stopTurn({required String conversationId});

  Future<void> respondToPrompt({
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

  Future<String> renameConversation({
    required String conversationId,
    required String title,
  });

  Future<void> deleteConversation({required String conversationId});

  Future<ChatHistoryPage> fetchHistory({
    required String conversationId,
    required int limit,
    int? afterId,
    int? beforeId,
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
