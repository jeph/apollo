import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/conversation_search.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';

final class ConversationSearchResults {
  factory from({
    required String query,
    required List<Conversation> conversations,
    required MessageSearchResult? searched,
  }) {
    final search = ConversationSearch(query);
    final matchesById = {
      for (final match in searched?.matches ?? const <MessageMatch>[])
        match.conversationId: match,
    };
    final awaitsMore = switch (searched?.reach) {
      MessageSearchReach.hasMore || MessageSearchReach.interrupted => true,
      _ => false,
    };
    final titles = _Ranked();
    final previews = _Ranked();
    final matched = <String, Conversation>{};
    for (final conversation in conversations) {
      final title = search.match(resolveConversationDisplayTitle(conversation));
      if (title != ConversationMatch.none) {
        titles.add(conversation, title);
      } else if (matchesById.containsKey(conversation.id)) {
        matched[conversation.id] = conversation;
      } else if (conversation.latestMessagePreview case final preview?) {
        previews.add(conversation, search.match(preview));
      }
    }
    return ConversationSearchResults._(
      byTitle: titles.all,
      byMessage: [
        for (final id in matchesById.keys) ?matched[id],
        if (!awaitsMore) ...previews.all,
      ],
      matches: matchesById,
    );
  }

  const new _({
    required this.byTitle,
    required this.byMessage,
    required this._matches,
  });

  final List<Conversation> byTitle;
  final List<Conversation> byMessage;
  final Map<String, MessageMatch> _matches;

  bool get isEmpty => byTitle.isEmpty && byMessage.isEmpty;

  MessageMatch? matchIn(Conversation conversation) => _matches[conversation.id];
}

final class _Ranked {
  final _exact = <Conversation>[];
  final _similar = <Conversation>[];

  List<Conversation> get all => [..._exact, ..._similar];

  void add(Conversation conversation, ConversationMatch match) {
    switch (match) {
      case ConversationMatch.exact:
        _exact.add(conversation);
      case ConversationMatch.similar:
        _similar.add(conversation);
      case ConversationMatch.none:
        return;
    }
  }
}
