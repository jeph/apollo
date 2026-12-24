import 'package:apollo/chat/domain/chat_prompt_models.dart';

/// The approval that waits beside the bubble during a Live call.
typedef BubbleApproval = ({
  String promptId,
  ChatApprovalPrompt prompt,

  /// While an answer is on its way, there is nothing to tap.
  bool isSubmitting,
  String? error,
});
