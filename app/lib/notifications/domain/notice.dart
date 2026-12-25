import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/chat_validation.dart';

enum NoticeKind { reply, question, approval, inbox, failure }

final class Notice {
  const new _(
    this.eventId,
    this.conversationId,
    this.kind,
    this.body, {
    this.promptId,
    this.messageId,
    this.afterMessageId,
  });

  final String eventId;
  final String conversationId;
  final NoticeKind kind;
  final String body;
  final String? promptId;
  final int? messageId;
  final int? afterMessageId;

  bool get isTransient =>
      messageId == null &&
      (kind == NoticeKind.failure || kind == NoticeKind.reply);

  /// Replies without an ID are passing remarks from Hermes.
  bool get canBeTold => kind != NoticeKind.reply || messageId != null;

  Notice afterMessage(int id) =>
      Notice._(eventId, conversationId, kind, body, afterMessageId: id);

  bool isReadThrough(int? throughId) {
    if (throughId == null) return false;
    if (messageId case final id?) return throughId >= id;
    return afterMessageId != null && throughId > afterMessageId!;
  }

  static Notice? fromEvent(ChatGatewayEvent event) {
    final id = event.eventId;
    if (id == null || id.isEmpty) return null;
    return switch (event) {
      ChatIncomingMessageEvent(:final message)
          when message.role == ChatMessageRole.assistant =>
        Notice._(
          id,
          message.conversationId,
          NoticeKind.reply,
          deriveMessagePreview(message.content),
          messageId: message.serverMessageId,
        ),
      ChatPromptEvent(:final prompt) when prompt.kind.isHermesWaiting =>
        Notice._(
          id,
          prompt.conversationId,
          prompt.kind == ChatPromptKind.approval
              ? NoticeKind.approval
              : NoticeKind.question,
          prompt.kind.waitingLabel,
          promptId: prompt.promptId,
        ),
      ChatInboxEvent(:final card)
          when !card.isRead && card.conversationId == null =>
        Notice._(
          id,
          inboxConversationId,
          NoticeKind.inbox,
          deriveMessagePreview(card.content),
        ),
      ChatTurnEvent(status: ChatTurnStatus.failed, :final conversationId) =>
        Notice._(
          id,
          conversationId,
          NoticeKind.failure,
          'Something went wrong',
        ),
      _ => null,
    };
  }
}
