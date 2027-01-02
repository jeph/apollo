import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/shared/keyboard.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

const List<LogicalKeyboardKey> _recentChatKeys = [
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6,
  LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8,
  LogicalKeyboardKey.digit9,
];

/// The shortcuts of every place that shows chats. [openRecentChat] gets the
/// place of the chat, from 0. [move] gets 1 for down and -1 for up.
Map<ShortcutActivator, VoidCallback> chatShortcuts({
  required VoidCallback search,
  required VoidCallback toggleList,
  required VoidCallback startChat,
  required VoidCallback openInbox,
  required ValueChanged<int> openRecentChat,
  required ValueChanged<int> move,
  required VoidCallback openSettings,
  required VoidCallback goBack,
}) {
  void next() => move(1);
  void previous() => move(-1);
  return {
    appShortcut(LogicalKeyboardKey.keyL): search,
    appShortcut(LogicalKeyboardKey.keyK): toggleList,
    appShortcut(LogicalKeyboardKey.keyT): startChat,
    appShortcut(LogicalKeyboardKey.digit0): openInbox,
    for (final (index, key) in _recentChatKeys.indexed)
      appShortcut(key): () => openRecentChat(index),
    if (usesCommandKey) ...{
      // Apple platforms can report the shifted or the unshifted character.
      appShortcut(LogicalKeyboardKey.bracketRight, shift: true): next,
      appShortcut(LogicalKeyboardKey.braceRight, shift: true): next,
      appShortcut(LogicalKeyboardKey.bracketLeft, shift: true): previous,
      appShortcut(LogicalKeyboardKey.braceLeft, shift: true): previous,
    } else ...{
      appShortcut(LogicalKeyboardKey.keyF): search,
      appShortcut(LogicalKeyboardKey.keyN): startChat,
      appShortcut(LogicalKeyboardKey.tab): next,
      appShortcut(LogicalKeyboardKey.tab, shift: true): previous,
    },
    settingsShortcut: openSettings,
    backShortcut: goBack,
  };
}

/// Goes down or up through the search, the Inbox and the chats, and on from the
/// other end.
void moveThroughChats(
  ChatController controller,
  int step, {
  required bool isSearching,
  required bool isInInbox,
  required VoidCallback search,
  required VoidCallback openInbox,
  required ValueChanged<int> openRecentChat,
}) {
  const searchStop = 0;
  const inboxStop = 1;
  const firstChat = 2;
  final chats = controller.conversations;
  final activeId = controller.activeConversationId;
  final active = chats.indexWhere((chat) => chat.id == activeId);
  final int current;
  if (isSearching) {
    current = searchStop;
  } else if (isInInbox) {
    current = inboxStop;
  } else if (active >= 0) {
    current = firstChat + active;
  } else {
    // An unlisted chat sits between the inbox and the most recent chat.
    current = step > 0 ? inboxStop : firstChat;
  }
  switch ((current + step) % (firstChat + chats.length)) {
    case searchStop:
      search();
    case inboxStop:
      openInbox();
    case final next:
      openRecentChat(next - firstChat);
  }
}

void focusSearchField(FocusNode focus) {
  focus.requestFocus();
  if (focus.context case final field?) {
    Actions.maybeInvoke(
      field,
      const SelectAllTextIntent(SelectionChangedCause.keyboard),
    );
  }
}
