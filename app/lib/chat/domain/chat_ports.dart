import 'dart:typed_data';

import 'package:apollo/android_control/domain/android_control.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

enum ChatTurnStatus { started, finished, stopped, failed }

enum ChatGatewayConnectionState { disconnected, connecting, connected }

extension type const ChatNetwork(int interfaceMask) {
  static const unknown = ChatNetwork(-1);
  static const offline = ChatNetwork(0);
}

abstract interface class ChatConnectivity() {
  Future<ChatNetwork> check();
  Stream<ChatNetwork> get changes;
}

/// Asks the system to let Apollo run and use the network in the background
/// until its messages are sent.
abstract interface class BackgroundSending() {
  Future<void> start();
  Future<void> stop();
}

enum ChatConversationAction { updated, deleted }

@immutable
final class ChatConnectionSnapshot with ValueEquality {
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
  List<Object?> get fields => [
    state,
    unreachableReason,
    disconnectedSince,
    detail,
  ];

  @override
  String toString() =>
      'ChatConnectionSnapshot(state: $state, '
      'unreachableReason: $unreachableReason, '
      'disconnectedSince: $disconnectedSince, detail: $detail)';
}

@immutable
final class const ChatReconnectPolicy({
  final Duration maxDelay = defaultMaxReconnectDelay,
}) {
  Duration delayForAttempt(int attempt, {required bool foreground}) {
    if (attempt <= 1) {
      return defaultInitialReconnectDelay;
    }
    var delayMs = defaultInitialReconnectDelay.inMilliseconds;
    final maxMs =
        (foreground ? maxDelay : backgroundMaxReconnectDelay).inMilliseconds;
    for (var i = 1; i < attempt && delayMs < maxMs; i++) {
      delayMs *= 2;
    }
    return Duration(milliseconds: delayMs > maxMs ? maxMs : delayMs);
  }
}

@immutable
final class const ChatGatewayTarget({
  required final Uri relayUri,
  required final String mailboxId,
  required final String deviceId,
  required final Uint8List deviceSecret,
  required final Uint8List pluginPublicKey,
  final String? relayPassword,
});

@immutable
final class ChatSendReceipt with ValueEquality {
  new({
    required this.deduplicated,
    this.pending = false,
    List<ChatAttachment> attachments = const [],
  }) : attachments = List.unmodifiable(attachments);

  final bool deduplicated;
  final bool pending;
  final List<ChatAttachment> attachments;

  @override
  List<Object?> get fields => [deduplicated, pending, attachments];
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
}

@immutable
final class const ConversationHistoryState({
  final int? oldestVerifiedServerMessageId,
  final bool hasMoreOlder = true,
  final bool isLoadingOlder = false,
  final bool hasVerifiedNewestPage = false,
}) with ValueEquality {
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
  List<Object?> get fields => [
    oldestVerifiedServerMessageId,
    hasMoreOlder,
    isLoadingOlder,
    hasVerifiedNewestPage,
  ];
}

@immutable
sealed class const ChatGatewayEvent({final String? eventId});

@immutable
final class const ChatNoticeSeenEvent(final String seenId)
    extends ChatGatewayEvent;

/// Hermes may have sent more that never arrived.
@immutable
final class const ChatConnectionLostEvent() extends ChatGatewayEvent;

@immutable
final class const ChatPendingMessageEvent(
  final PendingChatMessage message, {
  final bool removed = false,
}) extends ChatGatewayEvent;

@immutable
final class const ChatInboxEvent({required final InboxCard card, super.eventId})
    extends ChatGatewayEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [eventId, card];
}

@immutable
final class const ChatTurnEvent({
  required final String conversationId,
  required final ChatTurnStatus status,
  final String? clientMessageId,
  final String? error,
  super.eventId,
}) extends ChatGatewayEvent with ValueEquality {
  @override
  List<Object?> get fields => [
    eventId,
    conversationId,
    status,
    clientMessageId,
    error,
  ];
}

@immutable
final class const ChatIncomingMessageEvent(
  final IncomingChatMessage message, {
  super.eventId,
}) extends ChatGatewayEvent with ValueEquality {
  @override
  List<Object?> get fields => [eventId, message];
}

/// Something was said in a Live call after the message, without a new one.
@immutable
final class const ChatSpokenLinesEvent({
  required final String conversationId,
  required final int messageId,
  required final List<SpokenLine> lines,
}) extends ChatGatewayEvent;

@immutable
final class const ChatDeltaEvent({
  required final String conversationId,
  required final String delta,
  final bool reset = false,
}) extends ChatGatewayEvent with ValueEquality {
  @override
  List<Object?> get fields => [conversationId, delta, reset];
}

@immutable
final class const ChatStepEvent({
  required final String conversationId,
  required final ActivityStep step,
}) extends ChatGatewayEvent with ValueEquality {
  @override
  List<Object?> get fields => [conversationId, step];
}

@immutable
final class const ChatStepDeltaEvent({
  required final String conversationId,
  required final String stepId,
  required final String delta,
}) extends ChatGatewayEvent with ValueEquality {
  @override
  List<Object?> get fields => [conversationId, stepId, delta];
}

@immutable
final class const ChatConversationReadEvent({
  required final String conversationId,
  required final int throughId,
}) extends ChatGatewayEvent with ValueEquality {
  @override
  List<Object?> get fields => [conversationId, throughId];
}

@immutable
final class ChatConversationEvent extends ChatGatewayEvent with ValueEquality {
  new({
    required this.conversationId,
    required this.action,
    required DateTime timestamp,
    this.title,
    this.emoji,
    this.latestMessageId,
    DateTime? updatedAt,
  }) : timestamp = timestamp.toUtc(),
       updatedAt = updatedAt?.toUtc();

  final String conversationId;
  final ChatConversationAction action;
  final DateTime timestamp;
  final String? title;
  final String? emoji;
  final int? latestMessageId;
  final DateTime? updatedAt;

  bool get isEmojiOnly =>
      action == ChatConversationAction.updated &&
      emoji != null &&
      title == null &&
      latestMessageId == null &&
      updatedAt == null;

  @override
  List<Object?> get fields => [
    conversationId,
    action,
    timestamp,
    title,
    emoji,
    latestMessageId,
    updatedAt,
  ];
}

@immutable
final class const ChatPromptEvent(
  final ChatActivePrompt prompt, {
  super.eventId,
}) extends ChatGatewayEvent with ValueEquality {
  @override
  List<Object?> get fields => [eventId, prompt];
}

@immutable
final class const ChatPromptClosedEvent(final String promptId)
    extends ChatGatewayEvent
    with ValueEquality {
  @override
  List<Object?> get fields => [promptId];
}

/// Something Hermes wants from the device and waits for.
sealed class const ChatDeviceRequestEvent({
  required final String requestId,
  required final String conversationId,
}) extends ChatGatewayEvent;

@immutable
final class const ChatScreenRequestEvent({
  required super.requestId,
  required super.conversationId,
  final bool picture = true,
}) extends ChatDeviceRequestEvent with ValueEquality {
  @override
  List<Object?> get fields => [requestId, conversationId, picture];
}

final class const ChatAndroidActionEvent({
  required super.requestId,
  required super.conversationId,

  /// Null when Apollo can't tell what to do.
  required final AndroidAction? action,
}) extends ChatDeviceRequestEvent;

abstract interface class DeviceAnswers() {
  Future<void> shareScreen(String requestId, SharedScreen screen);

  Future<void> refuseScreen(String requestId, ScreenCaptureFailure reason);

  Future<void> reportAndroidAction(
    String requestId,
    AndroidActionResult result,
  );

  Future<void> reportAndroidFailure(
    String requestId,
    AndroidControlFailure failure,
  );
}

/// The requests come in after everything Hermes sent before them has had its
/// effect on the chats.
abstract interface class DeviceRequests() {
  Stream<ChatDeviceRequestEvent> get deviceRequests;

  /// Fires when Hermes gave up on every request it made so far.
  Stream<void> get connectionLosses;

  DeviceAnswers get deviceAnswers;
}

abstract interface class PushChannel() {
  Future<bool> beginPush({required String fid, required String requestId});

  Future<void> confirmPush({
    required String fid,
    required String requestId,
    required String challenge,
  });

  Future<void> clearPush();
}

/// What the device shows of the chats, and what Hermes may use it for.
@immutable
final class const VisibleChats({
  required final Set<String> conversationIds,
  required final Set<String> previews,
  final String? screenConversationId,
  final bool canControlAndroid = false,
  final String? tellingConversationId,
});

/// A Live call that goes on in a chat, where the user can type as well.
abstract interface class CallInChat() {
  String get conversationId;

  /// What was said since the last request belongs to the message [text].
  SpokenBefore takeSpokenBefore(String text);

  void followTyped(OutboxMessage message);
}

abstract interface class ChatGatewayClient() implements DeviceAnswers {
  void setAwaitingReply({required bool awaiting});

  /// Closes the connection within seconds if Hermes can no longer be reached.
  void checkConnection();

  void setVisibility(VisibleChats visible);

  Stream<ChatGatewayEvent> get events;

  Stream<ChatGatewayConnectionState> get connectionStates;

  ChatGatewayConnectionState get connectionState;

  Future<void> connect(ChatGatewayTarget target, {SyncPosition? syncFrom});

  PushChannel? pushChannel({
    required String mailboxId,
    required String deviceId,
  });

  Future<ChatSendReceipt> sendMessage(OutboxMessage message);

  /// With [clientMessageId], a whole call becomes a message of its own, and a
  /// chat if there is none yet. Without, the end of a call is added to the
  /// newest message, if there is one. Returns the ID of the message.
  Future<int?> addSpokenLines({
    required String conversationId,
    required List<SpokenLine> lines,
    String? clientMessageId,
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
    required ChatPromptResponse response,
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

abstract interface class ChatIdGenerator() {
  String nextConversationId();

  String nextClientMessageId();
}
