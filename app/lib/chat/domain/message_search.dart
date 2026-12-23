import 'dart:math' as math;

import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/shared/collections/list_equality.dart';
import 'package:meta/meta.dart';

@immutable
final class SnippetPart {
  const new(this.text, {this.isMatch = false});

  final String text;
  final bool isMatch;

  @override
  bool operator ==(Object other) =>
      other is SnippetPart && other.text == text && other.isMatch == isMatch;

  @override
  int get hashCode => Object.hash(text, isMatch);

  @override
  String toString() => isMatch ? '[$text]' : text;
}

@immutable
final class MessageMatch {
  const new({
    required this.conversationId,
    required this.messageId,
    required this.role,
    required this.sentAt,
    required this.matchCount,
    required this.snippet,
  });

  final String conversationId;
  final int messageId;
  final ChatMessageRole role;
  final DateTime sentAt;
  final int matchCount;
  final List<SnippetPart> snippet;

  @override
  bool operator ==(Object other) =>
      other is MessageMatch &&
      other.conversationId == conversationId &&
      other.messageId == messageId &&
      other.role == role &&
      other.sentAt == sentAt &&
      other.matchCount == matchCount &&
      listsEqual(other.snippet, snippet);

  @override
  int get hashCode => Object.hash(
    conversationId,
    messageId,
    role,
    sentAt,
    matchCount,
    Object.hashAll(snippet),
  );

  @override
  String toString() =>
      'MessageMatch($conversationId#$messageId, $matchCount: $snippet)';
}

typedef MessageMatchPage = ({List<MessageMatch> matches, bool hasMore});

enum MessageSearchReach { everything, hasMore, interrupted, deviceOnly }

typedef MessageSearchResult = ({
  List<MessageMatch> matches,
  MessageSearchReach reach,
});

final class WordQuery {
  new(String query)
    : terms = [
        for (final word in _words.allMatches(query.toLowerCase())) word[0]!,
      ];

  static const _excerptLead = 60;
  static const _excerptLength = 240;
  static const _letter = r'[\p{L}\p{M}\p{N}]';
  static final _words = RegExp('$_letter+', unicode: true);
  static final _space = RegExp(r'\s');

  final List<String> terms;
  late final List<RegExp> _patterns = [
    for (final term in terms) _pattern(_wordStartingWith(term)),
  ];
  late final RegExp _matchedWords = () {
    final word = _wordStartingWith('(?:${terms.join('|')})');
    return _pattern('$word(?:\\s+$word)*');
  }();

  static String _wordStartingWith(String start) =>
      '(?<!$_letter)$start$_letter*';

  static RegExp _pattern(String source) =>
      RegExp(source, unicode: true, caseSensitive: false);

  bool matches(String text) =>
      terms.isNotEmpty && _patterns.every((pattern) => pattern.hasMatch(text));

  List<SnippetPart> highlight(String text) {
    if (terms.isEmpty) return [SnippetPart(text)];
    final parts = <SnippetPart>[];
    var end = 0;
    for (final match in _matchedWords.allMatches(text)) {
      if (match.start > end) {
        parts.add(SnippetPart(text.substring(end, match.start)));
      }
      parts.add(SnippetPart(match[0]!, isMatch: true));
      end = match.end;
    }
    if (end < text.length) parts.add(SnippetPart(text.substring(end)));
    return parts;
  }

  List<SnippetPart> excerpt(String text) {
    final match = _matchedWords.firstMatch(text)?.start ?? 0;
    final from = match <= _excerptLead
        ? 0
        : _characterStart(
            text,
            math.max(
              match - _excerptLead,
              text.lastIndexOf(_space, match - _excerptLead ~/ 2) + 1,
            ),
          );
    final to = from + _excerptLength < text.length
        ? _characterStart(text, from + _excerptLength)
        : text.length;
    return highlight(
      '${from > 0 ? '…' : ''}${text.substring(from, to)}'
      '${to < text.length ? '…' : ''}',
    );
  }

  int _characterStart(String text, int index) {
    final isLowSurrogate = (text.codeUnitAt(index) & 0xFC00) == 0xDC00;
    return isLowSurrogate ? index - 1 : index;
  }
}
