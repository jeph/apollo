import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:material_ui/material_ui.dart';

const _conversationPalette = [
  Color(0xFFBCD9FF),
  Color(0xFFFFD4B5),
  Color(0xFFB7EAD8),
  Color(0xFFDECAFF),
  Color(0xFFFFE6A8),
  Color(0xFFB5E6F3),
  Color(0xFFFFC7D6),
  Color(0xFFD1EBB6),
  Color(0xFFC8CCFF),
  Color(0xFFF4C9ED),
];

Color conversationColorFor(String id) {
  var hash = 0;
  for (var i = 0; i < id.length; i++) {
    hash = (hash * 31 + id.codeUnitAt(i)) & 0x7fffffff;
  }
  return _conversationPalette[hash % _conversationPalette.length];
}

String conversationEmojiFor(String? emoji) {
  final glyph = emoji?.trim();
  return glyph == null || glyph.isEmpty ? '💬' : glyph;
}

class ConversationAvatar extends StatelessWidget {
  const new({required this.conversation, required this.diameter, super.key});

  final Conversation conversation;
  final double diameter;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: diameter,
        height: diameter,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: conversationColorFor(conversation.id),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            conversationEmojiFor(conversation.emoji),
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              inherit: false,
              color: ApolloColors.latte.ink,
              fontSize: diameter * 0.55,
            ),
          ),
        ),
      ),
    );
  }
}
