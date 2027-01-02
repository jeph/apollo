import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';

final _unseen = RegExp(r'(?![\n\t])[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]', unicode: true);

/// Characters that can't be seen could hide a part of the command or show it in
/// another order.
String visibleCommand(String command) =>
    command.replaceAllMapped(_unseen, (match) {
      final code = match[0]!.runes.single.toRadixString(16).toUpperCase();
      return '<U+${code.padLeft(4, '0')}>';
    });

/// Whether only someone who can read all of the command may choose [action].
bool needsWholeCommand(ChatPromptAction action) =>
    action.choice != denyApprovalChoice;

/// Two secondary actions in a row share a line.
List<List<ChatPromptAction>> approvalLines(List<ChatPromptAction> actions) {
  final lines = <List<ChatPromptAction>>[];
  for (final action in actions) {
    if (lines.lastOrNull case [final previous]
        when previous.style == ChatPromptActionStyle.secondary &&
            action.style == ChatPromptActionStyle.secondary) {
      lines.last = [previous, action];
    } else {
      lines.add([action]);
    }
  }
  return lines;
}
