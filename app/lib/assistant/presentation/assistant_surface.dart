import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:flutter/foundation.dart';

/// Connects the sheet with Apollo's own chats, wherever the sheet is drawn.
final class AssistantSurface({
  required final AssistantController _assistant,
  required final ChatController _primary,

  /// Shows the list of chats in the app, once the sheet is gone. Null where
  /// Apollo always shows it.
  final VoidCallback? _onOpenList,
}) {
  bool _opensList = false;
  bool _isDisposed = false;

  /// The chat in the sheet, while it is open.
  ChatController? get chat => _assistant.isOpen ? _assistant.chat : null;

  void dispose() {
    _isDisposed = true;
    _primary.visibility.assistant(null, open: false);
  }

  /// Tells the chats what the sheet shows.
  void report() {
    _primary.visibility.assistant(
      _assistant.place == AssistantPlace.chat
          ? chat?.activeConversationId
          : null,
      open: _assistant.isOpen,
      isInApp: _assistant.isInApp,
      screen: _assistant.screenConversationId,
      canControlAndroid: _assistant.canControlAndroid,
      isScreenInUse: _assistant.isScreenInUse,
      live: _assistant.liveConversationId,
      telling: _assistant.tellingConversationId,
    );
  }

  /// Call it when the sheet shows another [chat] or none.
  void chatChanged() {
    final opensList = _opensList && !_assistant.isOpen;
    _opensList = false;
    if (opensList) _onOpenList?.call();
  }

  Future<void> openApp() async {
    final settled = _assistant.settle();
    final from = _assistant.chat;
    // A new chat only gets its place once its first message is on its way.
    if (from.activeConversationId == null) await settled;
    if (_isDisposed || _assistant.chat != from) return;
    switch (_assistant.place) {
      case AssistantPlace.inbox:
        _primary.openInbox();
      case AssistantPlace.allChats:
        _opensList = true;
      case AssistantPlace.chat:
        _takeAlong(from);
    }
    await _assistant.openApp();
  }

  void _takeAlong(ChatController from) {
    final to = _primary;
    if (from.activeConversationId case final id?) {
      to.openConversation(id);
    } else if (from.activeInboxCard case final card?) {
      to.openInboxCard(card);
    } else {
      to.startNewConversation(id: from.page.newConversationId);
    }
    if (to.page.draft.isEmpty && to.page.draftAttachments.isEmpty) {
      // Its text field may be on the screen already.
      to.page.fillDraft(
        from.page.draft,
        attachments: from.page.draftAttachments,
      );
      // Nor may the one here write its text back, as an input method can.
      from.page.fillDraft('', attachments: const []);
    }
  }
}
