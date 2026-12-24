import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

class ConversationPreview extends StatefulWidget {
  const new({
    required this.text,
    required this.style,
    this.prefix = '',
    this.streaming = false,
    this.plain = false,
    super.key,
  });

  factory title(Conversation conversation, {required TextStyle style}) =>
      ConversationPreview(
        text: resolveConversationDisplayTitle(conversation),
        style: style,
        plain: conversation.title?.trim().isNotEmpty ?? false,
      );

  final String text;
  final TextStyle style;
  final String prefix;
  final bool streaming;
  final bool plain;

  @override
  State<ConversationPreview> createState() => _ConversationPreviewState();
}

class _ConversationPreviewState extends State<ConversationPreview> {
  static final _markup = RegExp(r'[*_`~\[<&\\@]|://|www\.|^(?:#{1,6}|[-+>]) ');
  (String, bool, Color)? _source;
  late TextSpan _span;

  @override
  Widget build(BuildContext context) {
    final text = widget.text;
    final direction = _directionOf(text);
    if (widget.plain || !_markup.hasMatch(text)) {
      return Text(
        widget.prefix.isEmpty ? text : '${widget.prefix}$text',
        style: widget.style,
        textDirection: direction,
        textAlign: TextAlign.left,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    final accent = context.apolloColors.accent;
    final source = (text, widget.streaming, accent);
    if (_source != source) {
      _span = _parsePreview(text, accent, streaming: widget.streaming);
      _source = source;
    }
    return Text.rich(
      widget.prefix.isEmpty
          ? _span
          : TextSpan(text: widget.prefix, children: [_span]),
      style: widget.style,
      textDirection: direction,
      textAlign: TextAlign.left,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

final _letter = RegExp(r'\p{L}', unicode: true);
final _rightToLeft = RegExp(
  '[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF'
  '\u{10800}-\u{10FFF}\u{1E800}-\u{1EFFF}]',
  unicode: true,
);

/// Follows the first letter, so that a long text loses its end and not its
/// start.
TextDirection _directionOf(String text) {
  final first = _letter.firstMatch(text)?[0];
  return first != null && _rightToLeft.hasMatch(first)
      ? TextDirection.rtl
      : TextDirection.ltr;
}

final _blockMarker = RegExp('^(#{1,6}|[-+*>]) ');
final _openDestination = RegExp(r'(?<!\\)\[[^\[\]]+\]\([^\s)]*$');
final _openLabel = RegExp(r'(?:^|\s)!?\[\p{L}[^\[\]`]*$', unicode: true);
final _openCode = RegExp(r'(?:^|\s)(`+)(?=[^`\s])[^`]*$');
final _openDelimiter = RegExp(
  r'(?:^|\s)(\*{1,3}|_{1,3}|~~)(?=[^\s*_~])[^*_~]*$',
);

String _completeTail(String source) {
  var text = source;
  final code = _openCode.firstMatch(text)?[1];
  if (code != null) return '$text$code';
  final link = _openDestination.firstMatch(text);
  if (link != null) {
    final end = text.indexOf('](', link.start) + 2;
    final suffix = text.endsWith('…') ? '…' : '';
    text = '${text.substring(0, end)})$suffix';
  } else if (_openLabel.hasMatch(text)) {
    text = '$text]()';
  }
  final delimiter = _openDelimiter.firstMatch(text)?[1];
  return delimiter == null ? text : '$text$delimiter';
}

TextSpan _parsePreview(String text, Color accent, {required bool streaming}) {
  final marker = _blockMarker.firstMatch(text);
  var body = marker == null ? text : text.substring(marker.end);
  if (streaming || body.endsWith('…')) body = _completeTail(body);
  final nodes = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  ).parseInline(body);
  return TextSpan(
    text: switch (marker?[1]) {
      '-' || '+' || '*' => '• ',
      _ => null,
    },
    style: text.startsWith('#') && marker != null ? _strong : null,
    children: [for (final node in nodes) _inlineSpan(node, accent)],
  );
}

const _strong = TextStyle(fontWeight: FontWeight.w600);

TextSpan _inlineSpan(md.Node node, Color accent) {
  if (node is! md.Element) return TextSpan(text: node.textContent);
  if (node.tag == 'img') return TextSpan(text: node.attributes['alt']);
  final style = switch (node.tag) {
    'a' => TextStyle(color: accent),
    'strong' => _strong,
    'em' => const TextStyle(fontStyle: FontStyle.italic),
    'del' => const TextStyle(decoration: TextDecoration.lineThrough),
    'code' => const TextStyle(fontFamily: apolloMonoFontFamily),
    _ => null,
  };
  final children = node.children ?? const <md.Node>[];
  if (children case [md.Text(:final text)]) {
    return TextSpan(text: text, style: style);
  }
  return TextSpan(
    style: style,
    children: [for (final child in children) _inlineSpan(child, accent)],
  );
}
