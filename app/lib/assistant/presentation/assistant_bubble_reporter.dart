import 'dart:async';

import 'package:apollo/assistant/domain/assistant_bubble.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_visibility.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Tells the assistant's bubble about all chats and the Inbox while Apollo is
/// paired.
final class AssistantBubbleReporter({
  required final AssistantBubbleRepository _bubble,
  required final AssistantController _assistant,
  required final ChatController _primary,
}) {
  this {
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _schedule());
    _syncChanges = _primary.conversationSyncChanges.listen((_) => _schedule());
    _primary.conversationListChanges.addListener(_schedule);
    _assistant.addListener(_schedule);
    _schedule();
  }

  late final AppLifecycleListener _lifecycle;
  late final StreamSubscription<void> _syncChanges;
  AssistantBubbleReport? _reported;
  bool _isScheduled = false;
  bool _isDisposed = false;

  void _schedule() {
    if (_isScheduled) return;
    _isScheduled = true;
    scheduleMicrotask(_report);
  }

  void _report() {
    _isScheduled = false;
    if (_isDisposed || !_assistant.isPaired) return;
    final chats = _primary.conversations;
    final complete =
        isChatVisible(WidgetsBinding.instance.lifecycleState) &&
        _primary.conversationsSynced;
    final haveLoaded = chats.isNotEmpty || complete;
    if (!haveLoaded) return;
    final newCard = _primary.inboxCards
        .where((card) => !card.isRead)
        .lastOrNull;
    final lastChat = _assistant.lastConversationId;
    final needsAnswer =
        lastChat != null && _primary.waitingPromptFor(lastChat) != null;
    final report = (
      news: {
        for (final chat in chats)
          if (_hasNews(chat.id))
            chat.id: (at: chat.updatedAt, messageId: chat.latestMessageId),
        if (newCard != null)
          inboxConversationId: (
            at: newCard.createdAt,
            messageId: newCard.cardId,
          ),
      },
      lastChat: lastChat,
      needsAnswer: switch (needsAnswer) {
        true => true,
        false => _primary.conversationsSynced ? false : null,
      },
      complete: complete,
    );
    if (_reported case final reported?
        when mapEquals(reported.news, report.news) &&
            reported.lastChat == report.lastChat &&
            reported.needsAnswer == report.needsAnswer &&
            reported.complete == report.complete) {
      return;
    }
    _reported = report;
    unawaited(_bubble.report(report));
  }

  /// While Hermes works in a chat, its newest message can be the user's own.
  bool _hasNews(String id) =>
      _primary.isConversationUnread(id) &&
      (!_primary.isConversationWorking(id) ||
          _primary.waitingPromptFor(id) != null);

  void dispose() {
    _isDisposed = true;
    _lifecycle.dispose();
    unawaited(_syncChanges.cancel());
    _primary.conversationListChanges.removeListener(_schedule);
    _assistant.removeListener(_schedule);
  }
}
