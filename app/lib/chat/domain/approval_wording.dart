import 'package:apollo/chat/domain/chat_prompt_models.dart';

const approvalQuestion = 'Run this command?';
const approvalReasonLabel = 'Why it was flagged';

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
  if (timeoutSeconds < 60) {
    return timeoutSeconds == 1 ? '1 second' : '$timeoutSeconds seconds';
  }
  final minutes = timeoutSeconds ~/ 60;
  final remainderSeconds = timeoutSeconds % 60;
  final minuteText = minutes == 1 ? '1 minute' : '$minutes minutes';
  if (remainderSeconds == 0) {
    return minuteText;
  }
  final secondText = remainderSeconds == 1
      ? '1 second'
      : '$remainderSeconds seconds';
  return '$minuteText $secondText';
}
