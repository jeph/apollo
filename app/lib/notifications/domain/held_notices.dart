import 'package:apollo/notifications/domain/notice.dart';

/// Keeps back the notices of the chat whose news the voice is telling, until
/// it is clear that one stays unread.
final class HeldNotices() {
  String? _conversationId;
  final _notices = <String, Notice>{};

  /// Starts with the notices of [conversationId], and returns those of the chat
  /// before it that nobody has seen.
  List<Notice> startFor(String? conversationId) {
    if (conversationId == _conversationId) return const [];
    _conversationId = conversationId;
    final left = [..._notices.values];
    _notices.clear();
    return left;
  }

  bool hold(Notice notice) {
    if (notice.conversationId != _conversationId || !notice.canBeTold) {
      return false;
    }
    _notices[notice.eventId] = notice;
    return true;
  }

  Notice? remove(String eventId) => _notices.remove(eventId);

  void onRead(Map<String, int> positions) => _notices.removeWhere(
    (_, notice) => notice.isReadThrough(positions[notice.conversationId]),
  );

  void onPromptClosed(String promptId) =>
      _notices.removeWhere((_, notice) => notice.promptId == promptId);

  void onDeleted(String conversationId) => _notices.removeWhere(
    (_, notice) => notice.conversationId == conversationId,
  );
}
