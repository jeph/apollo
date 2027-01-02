import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/chat_validation.dart';

enum NoticeKind { reply, question, approval, inbox, failure }

final class const Notice._(
  final String eventId,
  final String conversationId,
  final NoticeKind kind,
  final String body, {
  final String? promptId,
  final int? messageId,
  final int? afterMessageId,
  final int? cardId,
  final String? inboxTitle,
  final String? preview,
}) {
  bool get isTransient => kind == NoticeKind.failure;

  Notice afterMessage(int id) => Notice._(
    eventId,
    conversationId,
    kind,
    body,
    afterMessageId: id,
    preview: preview,
  );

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
          when message.role == ChatMessageRole.assistant &&
              message.serverMessageId != null =>
        Notice._(
          id,
          message.conversationId,
          NoticeKind.reply,
          deriveMessagePreview(message.content),
          messageId: message.serverMessageId,
          preview: message.content.isEmpty
              ? message.attachments.firstOrNull?.name ?? 'New reply'
              : message.content,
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
          inboxTitle: card.title,
          cardId: card.cardId,
          preview: card.content,
        ),
      ChatTurnEvent(
        status: ChatTurnStatus.failed,
        :final conversationId,
        :final error,
      ) =>
        Notice._(
          id,
          conversationId,
          NoticeKind.failure,
          'Something went wrong',
          preview: error == null || error.isEmpty ? null : error,
        ),
      _ => null,
    };
  }
}
