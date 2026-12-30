import 'package:apollo/live/domain/live_chat.dart';

/// One readable line per event, without IDs that differ in every run.
String describe(LiveChatEvent event) => switch (event) {
  NewsArrived(:final news) => [
    news.kind.name,
    if (news.request case final request?) ' for "$request"',
    if (news.text.isNotEmpty) '\n→ ${news.text}',
  ].join(),
  NewsWithdrawn(:final newsId) => 'withdrawn ${newsId.split(':').first}',
  ProgressNoted(:final text) => 'note\n→ $text',
  RequestTyped(:final messageId, :final text) => 'typed $messageId "$text"',
  TalkChanged(:final lines) => 'talk of ${lines.length} lines',
  RequestFinished(:final requestId) => 'finished $requestId',
  StopAsked() => 'stop asked',
  DeviceTaskChanged(task: null) => 'device off limits',
  DeviceTaskChanged(:final task?) => 'device for ${task.id}',
  ApprovalChanged(approval: null) => 'approval gone',
  ApprovalChanged(:final approval?) => [
    'approval of "${approval.prompt.command}"',
    if (approval.isSubmitting) 'submitting',
    if (approval.error case final error?) 'failed: $error',
  ].join(' '),
};
