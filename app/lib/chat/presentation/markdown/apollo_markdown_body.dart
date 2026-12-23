import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/presentation/clipboard_copy_feedback.dart';
import 'package:apollo/chat/presentation/external_links.dart';
import 'package:apollo/chat/presentation/markdown/catppuccin_code_theme.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

typedef ApolloMarkdownLinkHandler = void Function(String text, String? href);

final md.ExtensionSet _extensionSet = md.ExtensionSet.gitHubFlavored;

class ApolloMarkdownBody extends StatelessWidget {
  const new({
    required this.data,
    this.selectable = true,
    this.streaming = false,
    this.streamGeneration,
    this.onTapLink,
    this.highlighter,
    super.key,
  });

  final String data;
  final bool streaming;
  final int? streamGeneration;
  final bool selectable;
  final ApolloMarkdownLinkHandler? onTapLink;
  final ApolloCodeHighlighter? highlighter;

  static const _blockSpacing = 10.0;
  static const paragraphPadding = EdgeInsets.only(bottom: 8);

  @override
  Widget build(BuildContext context) {
    if (streaming) return _StreamingMarkdown(body: this);
    return _section(data);
  }

  Widget _section(String source, {bool live = false}) => _MarkdownSection(
    data: source,
    selectable: selectable,
    streaming: live,
    onTapLink: onTapLink,
    highlighter: highlighter,
  );
}

class _StreamingMarkdown extends StatefulWidget {
  const new({required this.body});

  final ApolloMarkdownBody body;

  @override
  State<_StreamingMarkdown> createState() => _StreamingMarkdownState();
}

class _StreamingMarkdownState extends State<_StreamingMarkdown> {
  static final _boundary = RegExp(
    r'\n\r?\n(?=\S)|^( {0,3}(?:`{3,}|~{3,})[ \t]*)\r?\n',
    multiLine: true,
  );
  static final _referenceDefinition = RegExp(r'(?:^|\n)[ ]{0,3}\[[^\]\n]+\]:');
  static final _content = RegExp(r'\S');
  final _stable = <Widget>[];
  var _start = 0;
  var _hasDefinitions = false;

  @override
  void initState() {
    super.initState();
    _update(0);
  }

  @override
  void didUpdateWidget(_StreamingMarkdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.body;
    final body = widget.body;
    final isKnownAppend =
        body.streamGeneration != null &&
        body.streamGeneration == old.streamGeneration &&
        body.data.length >= old.data.length;
    if (body.selectable != old.selectable ||
        body.onTapLink != old.onTapLink ||
        body.highlighter != old.highlighter ||
        (!isKnownAppend && !body.data.startsWith(old.data))) {
      _stable.clear();
      _start = 0;
      _hasDefinitions = false;
      _update(0);
    } else if (body.data.length != old.data.length) {
      _update(old.data.length);
    }
  }

  void _update(int previousLength) {
    final data = widget.body.data;
    if (_hasDefinitions) return;
    final lineStart = previousLength <= 0
        ? 0
        : data.lastIndexOf('\n', previousLength - 1) + 1;
    // Link and footnote definitions can change any earlier block.
    if (_referenceDefinition.hasMatch(data.substring(lineStart))) {
      _hasDefinitions = true;
      _stable.clear();
      _start = 0;
      return;
    }

    final from = math.max(_start, math.min(lineStart, previousLength - 3));
    RegExpMatch? previous;
    RegExpMatch? last;
    for (final candidate in _boundary.allMatches(data, from)) {
      previous = last;
      last = candidate;
    }
    if (last == null || _settle(data, last)) return;
    if (previous != null) _settle(data, previous);
  }

  bool _settle(String data, RegExpMatch boundary) {
    // An open fence consumes the extra blank line. A closed top-level fence
    // leaves it for the parser to recognize as a separate empty block.
    final fence = boundary[1] != null;
    final lines = LineSplitter.split(data, _start, boundary.end);
    final parser = md.BlockParser([
      for (final line in lines) md.Line(line),
      if (fence) md.Line(''),
    ], md.Document(extensionSet: _extensionSet, encodeHtml: false));
    final blocks = parser.parseLines();
    if (blocks.isEmpty || parser.currentSyntax is! md.EmptyBlockSyntax) {
      return false;
    }
    if (fence && parser.previousSyntax is! md.FencedCodeBlockSyntax) {
      return false;
    }
    final end = fence ? boundary.end : boundary.start + 1;
    _stable.add(widget.body._section(data.substring(_start, end)));
    _start = end;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.body.data;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: ApolloMarkdownBody._blockSpacing,
      children: [
        ..._stable,
        if (_start == 0 || data.indexOf(_content, _start) >= 0)
          widget.body._section(
            _start == 0 ? data : data.substring(_start),
            live: true,
          ),
      ],
    );
  }
}

class _MarkdownSection extends StatelessWidget {
  const new({
    required this.data,
    required this.selectable,
    required this.streaming,
    required this.onTapLink,
    required this.highlighter,
  });

  final String data;
  final bool selectable;
  final bool streaming;
  final ApolloMarkdownLinkHandler? onTapLink;
  final ApolloCodeHighlighter? highlighter;

  static final _styles = Expando<MarkdownStyleSheet>();

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final brightness = Theme.of(context).brightness;
    final selectLocally =
        selectable && SelectionContainer.maybeOf(context) == null;

    return MarkdownBody(
      data: data,
      selectable: selectLocally,
      contextMenuBuilder: (_, state) =>
          AdaptiveTextSelectionToolbar.editableText(editableTextState: state),
      softLineBreak: true,
      extensionSet: _extensionSet,
      styleSheet: _styles[colors] ??= _buildStyleSheet(colors),
      onTapLink: (text, href, _) {
        if (onTapLink case final handler?) {
          handler(text, href);
          return;
        }
        unawaited(ExternalLinks.openHref(context, href));
      },
      builders: <String, MarkdownElementBuilder>{
        'pre': _CodeBlockElementBuilder(
          colors: colors,
          brightness: brightness,
          highlighter: highlighter,
          streaming: streaming,
          selectable: selectLocally,
        ),
      },
    );
  }

  static MarkdownStyleSheet _buildStyleSheet(ApolloColors colors) {
    final body = ApolloTypography.message(colors);
    final strong = ApolloTypography.body(colors)
        .copyWith(fontWeight: FontWeight.w600);
    final inlineCode = ApolloTypography.inlineCode(colors)
        .copyWith(backgroundColor: colors.sunk);

    return MarkdownStyleSheet(
      p: body,
      pPadding: ApolloMarkdownBody.paragraphPadding,
      a: body.copyWith(
        color: colors.accent,
        decoration: TextDecoration.underline,
        decorationColor: colors.accent,
      ),
      strong: strong,
      em: body.copyWith(fontStyle: FontStyle.italic),
      del: body.copyWith(
        color: colors.ink2,
        decoration: TextDecoration.lineThrough,
      ),
      h1: ApolloTypography.title(colors)
          .copyWith(fontSize: 24, height: 32 / 24, fontWeight: FontWeight.w700),
      h1Padding: const EdgeInsets.only(top: 12, bottom: 6),
      h2: ApolloTypography.title(colors)
          .copyWith(fontSize: 20, height: 28 / 20, fontWeight: FontWeight.w700),
      h2Padding: const EdgeInsets.only(top: 12, bottom: 6),
      h3: ApolloTypography.title(colors).copyWith(
        fontSize: 17.5,
        height: 24 / 17.5,
        fontWeight: FontWeight.w600,
      ),
      h3Padding: const EdgeInsets.only(top: 10, bottom: 4),
      h4: strong,
      h5: strong.copyWith(color: colors.ink2),
      h6: ApolloTypography.sectionLabel(colors),
      code: inlineCode,
      codeblockDecoration: const BoxDecoration(),
      codeblockPadding: EdgeInsets.zero,
      blockquote: body.copyWith(color: colors.ink2),
      blockquotePadding: const EdgeInsets.fromLTRB(14, 8, 12, 8),
      blockquoteDecoration: BoxDecoration(
        color: colors.raise,
        border: Border(left: BorderSide(color: colors.accent, width: 3)),
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(10)),
      ),
      listBullet: body.copyWith(
        color: colors.ink2,
        fontWeight: FontWeight.w600,
      ),
      listIndent: 20,
      listBulletPadding: const EdgeInsets.only(right: 6),
      blockSpacing: ApolloMarkdownBody._blockSpacing,
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.line)),
      ),
      tableHead: body.copyWith(fontSize: 14.5, fontWeight: FontWeight.w600),
      tableBody: body.copyWith(fontSize: 14.5),
      tableBorder: TableBorder.all(
        color: colors.line2,
        borderRadius: BorderRadius.circular(12),
      ),
      tableColumnWidth: const IntrinsicColumnWidth(),
      tableCellsPadding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 8,
      ),
      tableCellsDecoration: BoxDecoration(color: colors.raise),
      tablePadding: const EdgeInsets.symmetric(vertical: 4),
    );
  }
}

final class _CodeBlockElementBuilder extends MarkdownElementBuilder {
  new({
    required this.colors,
    required this.brightness,
    required this.highlighter,
    required this.streaming,
    required this.selectable,
  });

  final ApolloColors colors;
  final Brightness brightness;
  final ApolloCodeHighlighter? highlighter;
  final bool streaming;
  final bool selectable;

  @override
  bool isBlockElement() => true;

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final extracted = _extractCodeBlock(element);
    return _ApolloCodeBlockCard(
      code: extracted.code,
      language: extracted.language,
      colors: colors,
      brightness: brightness,
      highlighter: highlighter,
      streaming: streaming,
      selectable: selectable,
    );
  }

  ({String code, String? language}) _extractCodeBlock(md.Element preElement) {
    if (preElement.children case [final md.Element code]
        when code.tag == 'code') {
      return (
        code: _trimSingleTrailingNewline(code.textContent),
        language: _parseLanguageFromClass(code.attributes['class']),
      );
    }
    return (
      code: _trimSingleTrailingNewline(preElement.textContent),
      language: null,
    );
  }

  static String? _parseLanguageFromClass(String? rawClass) {
    if (rawClass == null) {
      return null;
    }
    for (final token in rawClass.split(' ')) {
      if (token.startsWith('language-') && token.length > 'language-'.length) {
        return token.substring('language-'.length).trim();
      }
    }
    return null;
  }

  static String _trimSingleTrailingNewline(String text) {
    if (text.endsWith('\n')) {
      return text.substring(0, text.length - 1);
    }
    return text;
  }
}

class _ApolloCodeBlockCard extends StatefulWidget {
  const new({
    required this.code,
    required this.language,
    required this.colors,
    required this.brightness,
    required this.highlighter,
    required this.streaming,
    required this.selectable,
  });

  final String code;
  final String? language;
  final ApolloColors colors;
  final Brightness brightness;
  final ApolloCodeHighlighter? highlighter;
  final bool streaming;
  final bool selectable;

  @override
  State<_ApolloCodeBlockCard> createState() => _ApolloCodeBlockCardState();
}

class _ApolloCodeBlockCardState extends State<_ApolloCodeBlockCard>
    with ClipboardCopyFeedbackMixin {
  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final codeStyle = ApolloTypography.mono(colors).copyWith(height: 20 / 13);
    final highlighted = widget.streaming
        ? TextSpan(
            text: widget.code,
            style: ApolloCodeHighlighter.plainStyle(
              codeStyle,
              widget.brightness,
            ),
          )
        : (widget.highlighter ?? ApolloCodeHighlighter.shared).highlight(
            code: widget.code,
            baseStyle: codeStyle,
            brightness: widget.brightness,
            language: widget.language,
          );
    final label = (widget.language == null || widget.language!.trim().isEmpty)
        ? 'code'
        : widget.language!.trim();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: colors.sunk,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            SelectionContainer.disabled(
              child: _CodeBlockHeader(
                label: label,
                copied: isCopied,
                colors: colors,
                onCopy: () => unawaited(copyTextWithFeedback(widget.code)),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: widget.selectable
                  ? SelectableText.rich(highlighted)
                  : Text.rich(highlighted),
            ),
          ],
        ),
      ),
    );
  }
}

class _CodeBlockHeader extends StatelessWidget {
  const new({
    required this.label,
    required this.copied,
    required this.colors,
    required this.onCopy,
  });

  final String label;
  final bool copied;
  final ApolloColors colors;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final actionColor = copied ? colors.accent : colors.ink2;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: ApolloTypography.mono(colors)
                  .copyWith(fontSize: 12, color: colors.ink3),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          ApolloInkWell(
            onTap: onCopy,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    copied ? Icons.check_rounded : Icons.copy_rounded,
                    size: 14,
                    color: actionColor,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    copied ? 'Copied' : 'Copy',
                    style: ApolloTypography.caption(colors)
                        .copyWith(color: actionColor),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
