import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/shared/wording.dart';

const approvalQuestion = 'Run this command?';
const approvalReasonLabel = 'Why it was flagged';

/// Beside the bubble, instead of the reason, when the command doesn't fit.
const approvalTooLong =
    'Not everything fits here. Open the chat to read all of it and answer.';
const approvalOpenChat = 'Open chat';

String? approvalReason(ChatApprovalPrompt approval) {
  final reason = approval.reason?.trim();
  return reason == null || reason.isEmpty ? null : reason;
}

String? approvalDeadline(ChatApprovalPrompt approval) {
  final seconds = approval.timeoutSeconds;
  if (seconds == null || seconds <= 0) return null;
  return "It won't run unless you answer within ${_duration(seconds)}.";
}

String _duration(int timeoutSeconds) {
  final minutes = timeoutSeconds ~/ 60;
  final seconds = timeoutSeconds % 60;
  return [
    if (minutes > 0) counted(minutes, 'minute'),
    if (seconds > 0) counted(seconds, 'second'),
  ].join(' ');
}
