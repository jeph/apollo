import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:meta/meta.dart';

@immutable
final class SharedContent {
  new({
    this.text,
    this.question = '',
    this.conversationId,
    this.useCurrent = false,
    List<OutgoingAttachment> attachments = const [],
  }) : attachments = List.unmodifiable(attachments);

  final String? text;
  final String question;
  final String? conversationId;
  final bool useCurrent;
  final List<OutgoingAttachment> attachments;

  bool get isEmpty => (text?.trim().isEmpty ?? true) && attachments.isEmpty;
}

typedef ShareDestination = ({
  String id,
  String title,
  String preview,
  bool draft,
});

abstract interface class SharedContentReceiver {
  Stream<SharedContent> get sharedContent;
  Future<void> publish(List<ShareDestination> destinations);
  Future<void> clear();
  void dispose();
}

final class SharedContentException implements Exception {
  const new(this.message);
  final String message;

  @override
  String toString() => message;
}
