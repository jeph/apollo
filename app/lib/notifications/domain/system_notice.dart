final class SystemNotice {
  const new({
    required this.destination,
    required this.tag,
    required this.id,
    required this.title,
    required this.body,
    required this.waiting,
    this.messageId,
  });

  final String destination;
  final String tag;
  final int id;
  final String title;
  final String body;
  final bool waiting;
  final int? messageId;
}
