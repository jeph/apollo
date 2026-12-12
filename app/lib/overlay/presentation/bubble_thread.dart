import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:material_ui/material_ui.dart';

class BubbleThread extends StatelessWidget {
  const new({required this.controller, required this.expanded, super.key});

  final ChatController controller;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    return ConversationScreen.fromController(
      controller: controller,
      onOpenMenu: null,
      compact: !expanded,
    );
  }
}
