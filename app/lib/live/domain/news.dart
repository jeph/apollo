import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

enum NewsKind { result, failure, question, approval, unrequested }

/// Something from Hermes that the user should hear.
@immutable
final class News with ValueEquality {
  const new({
    required this.id,
    required this.kind,
    required this.text,
    this.request,
  });

  /// Approvals are answered with a tap, so the voice only says that one is
  /// waiting and never learns what it is for.
  const new approval({required this.id, this.request})
    : kind = NewsKind.approval,
      text = '';

  /// The id of the message or question in the chat.
  final String id;
  final NewsKind kind;
  final String text;

  /// What the user had asked for, in their words.
  final String? request;

  @override
  List<Object?> get fields => [id, kind, text, request];
}

enum NewsOutcome { told, leftUnread }

/// News that was left unread can still be told later, when the voice brings it
/// up by itself.
typedef NewsReport = ({String newsId, NewsOutcome outcome});
