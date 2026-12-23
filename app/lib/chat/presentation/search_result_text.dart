import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:material_ui/material_ui.dart';

class HighlightedText extends StatelessWidget {
  const new({
    required this.parts,
    required this.style,
    this.prefix = '',
    this.maxLines = 1,
    super.key,
  });

  final List<SnippetPart> parts;
  final TextStyle style;
  final String prefix;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final highlight = TextStyle(
      color: colors.ink,
      backgroundColor: colors.wash,
      fontWeight: FontWeight.w600,
    );
    return Text.rich(
      TextSpan(
        text: prefix,
        children: [
          for (final part in parts)
            TextSpan(text: part.text, style: part.isMatch ? highlight : null),
        ],
      ),
      style: style,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }
}

TextStyle _snippetStyle(ApolloColors colors) {
  final size = isDesktop ? 12.5 : 14.5;
  return ApolloTypography.rowValue(colors)
      .copyWith(fontSize: size, height: 20 / size, color: colors.ink2);
}

class HighlightedPreview extends StatelessWidget {
  const new({required this.text, required this.words, super.key});

  final String text;
  final WordQuery words;

  @override
  Widget build(BuildContext context) => HighlightedText(
    parts: plainSnippet(words.highlight(text)),
    style: _snippetStyle(context.apolloColors),
  );
}

class MessageMatchSnippet extends StatelessWidget {
  const new({required this.match, super.key});

  final MessageMatch match;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final others = match.matchCount - 1;
    final style = _snippetStyle(colors);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HighlightedText(
          prefix: match.role == ChatMessageRole.user ? 'You: ' : '',
          parts: plainSnippet(match.snippet),
          style: style,
          maxLines: 3,
        ),
        if (others > 0)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              '$others more in this chat',
              style: style.copyWith(
                color: colors.accent,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
      ],
    );
  }
}

final _link = RegExp(r'!?\[([^\[\]]+)\]\([^()\s]*\)');
final _tableRule = RegExp(r'[|\s:]*-{3,}[|\s:-]*');
final _lineMarker = RegExp(r'\n\s*(?:#{1,6}|[-+*>])\s+');
final _emphasis = RegExp(r'\*\*|~~|`+');
final _space = RegExp(r'\s+');

List<SnippetPart> plainSnippet(List<SnippetPart> parts) => [
  for (final (index, part) in parts.indexed)
    if (_plainText(part.text, startsLine: index == 0) case final text
        when text.isNotEmpty)
      SnippetPart(text, isMatch: part.isMatch),
];

String _plainText(String source, {required bool startsLine}) {
  final text = (startsLine ? '\n$source' : source)
      .replaceAll(_tableRule, ' ')
      .replaceAll(_lineMarker, ' ')
      .replaceAllMapped(_link, (link) => link[1]!)
      .replaceAll(_emphasis, '')
      .replaceAll(_space, ' ');
  return startsLine ? text.trimLeft() : text;
}
