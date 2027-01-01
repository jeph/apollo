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
