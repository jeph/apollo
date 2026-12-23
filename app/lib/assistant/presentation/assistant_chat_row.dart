import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:flutter/widgets.dart';

/// Fills the width it is given and is [height] tall. The X for removing chats
/// draws itself over the whole screen while a chat is dragged.
class AssistantChatRow extends StatefulWidget {
  const new({
    required this.chat,
    required this.shelf,
    required this.seatKey,
    required this.place,
    required this.onNewChat,
    required this.onOpenChat,
    required this.onOpenAll,
    super.key,
  });

  static const height = 62.0;
  static const circle = 52.0;

  final ChatController chat;
  final ChatShelf shelf;

  /// The slot where Android draws the living bubble.
  final Key seatKey;
  final AssistantPlace place;
  final VoidCallback onNewChat;
  final ValueChanged<String> onOpenChat;
  final VoidCallback onOpenAll;

  @override
  State<AssistantChatRow> createState() => _AssistantChatRowState();
}

class _AssistantChatRowState extends State<AssistantChatRow> {
  @override
  Widget build(BuildContext context) => SizedBox(
    height: AssistantChatRow.height,
    child: Align(
      alignment: Alignment.centerLeft,
      child: SizedBox.square(
        key: widget.seatKey,
        dimension: AssistantChatRow.circle,
      ),
    ),
  );
}
