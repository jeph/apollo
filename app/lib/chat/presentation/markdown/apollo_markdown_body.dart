import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/presentation/clipboard_copy_feedback.dart';
import 'package:apollo/chat/presentation/external_links.dart';
import 'package:apollo/chat/presentation/markdown/catppuccin_code_theme.dart';
import 'package:apollo/chat/presentation/markdown/markdown_blocks.dart';
import 'package:apollo/chat/presentation/markdown/progressive_column.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

class ApolloMarkdownBody extends StatelessWidget {
  const new({
    required this.data,
    this.selectable = true,
    this.streaming = false,
    this.streamGeneration,
    this.highlighter,
    super.key,
  });

  final String data;
  final bool streaming;
  final int? streamGeneration;
  final bool selectable;
  final ApolloCodeHighlighter? highlighter;

  static const _blockSpacing = 10.0;
  static const paragraphPadding = EdgeInsets.only(bottom: 8);

  @override
  Widget build(BuildContext context) => streaming
      ? _StreamingMarkdown(body: this)
      : _CompletedMarkdown(body: this);

  _MarkdownBlock _block(md.Element node, {bool openCode = false}) =>
      _MarkdownBlock(
        node: node,
        selectable: selectable,
        openCode: openCode,
        highlighter: highlighter,
      );
}

/// Marks a list of messages that is read from the bottom up. Long messages in
/// it appear over several frames, and [retained] keeps them for the way back.
class MarkdownHistoryScope extends InheritedWidget {
  const new({required this.retained, required super.child, super.key});

  final RetainedMarkdown? retained;

  static MarkdownHistoryScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MarkdownHistoryScope>();

  @override
  bool updateShouldNotify(MarkdownHistoryScope oldWidget) =>
      retained != oldWidget.retained;
}

/// The long messages that stay built after they scroll out of view.
final class RetainedMarkdown {
  new({this.capacity = _defaultCapacity});

  static const _defaultCapacity = 60000;
  static const _minLength = 1000;

  final int capacity;
  final _messages = LinkedHashMap<_CompletedMarkdownState, int>.identity();
  int _length = 0;

  void _add(_CompletedMarkdownState message) {
    final length = message.widget.body.data.length;
    if (length < _minLength) return;
    _remove(message);
    _messages[message] = length;
    _length += length;
    message._retain(true);
    while (_length > capacity && _messages.length > 1) {
      final oldest = _messages.keys.first;
      _remove(oldest);
      oldest._retain(false);
    }
  }

  void _remove(_CompletedMarkdownState message) =>
      _length -= _messages.remove(message) ?? 0;
}

class _CompletedMarkdown extends StatefulWidget {
  const new({required this.body});

  final ApolloMarkdownBody body;

  @override
  State<_CompletedMarkdown> createState() => _CompletedMarkdownState();
}

class _CompletedMarkdownState extends State<_CompletedMarkdown>
    with AutomaticKeepAliveClientMixin {
  late List<Widget> _blocks;
  RetainedMarkdown? _retainedMarkdown;
  bool _isRetained = false;

  @override
  bool get wantKeepAlive => _isRetained;

  @override
  void initState() {
    super.initState();
    _parse();
  }

  @override
  void didUpdateWidget(_CompletedMarkdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.body;
    final body = widget.body;
    if (body.data != old.data ||
        body.selectable != old.selectable ||
        body.highlighter != old.highlighter) {
      _parse();
    }
  }

  @override
  void dispose() {
    _retainedMarkdown?._remove(this);
    super.dispose();
  }

  void _parse() => _blocks = [
    for (final node in parseMarkdownBlocks(widget.body.data))
      widget.body._block(node),
  ];

  void _handleComplete() {
    if (mounted) _retainedMarkdown?._add(this);
  }

  void _retain(bool value) {
    _isRetained = value;
    updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final history = MarkdownHistoryScope.maybeOf(context);
    _retainedMarkdown = history?.retained;
    if (history == null) return _MarkdownColumn(children: _blocks);
    return ProgressiveColumn(
      spacing: ApolloMarkdownBody._blockSpacing,
      onComplete: _handleComplete,
      children: _blocks,
    );
  }
}

class _MarkdownColumn extends Column {
  const new({required super.children})
    : super(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: ApolloMarkdownBody._blockSpacing,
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
  var _blocks = <_MarkdownBlock>[];
  var _settled = 0;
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
        body.highlighter != old.highlighter ||
        (!isKnownAppend && !body.data.startsWith(old.data))) {
      _blocks = [];
      _settled = 0;
      _start = 0;
      _hasDefinitions = false;
      _update(0);
    } else if (body.data.length != old.data.length) {
      _update(old.data.length);
    }
  }

  void _update(int previousLength) {
    _settleFinished(previousLength);
    _replaceFrom(_settled, widget.body.data.substring(_start), live: true);
  }

  void _settleFinished(int previousLength) {
    final data = widget.body.data;
    if (_hasDefinitions) return;
    final lineStart = previousLength <= 0
        ? 0
        : data.lastIndexOf('\n', previousLength - 1) + 1;
    // Link and footnote definitions can change any earlier block.
    if (_referenceDefinition.hasMatch(data.substring(lineStart))) {
      _hasDefinitions = true;
      _settled = 0;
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
    ], newMarkdownDocument());
    final blocks = parser.parseLines();
    if (blocks.isEmpty || parser.currentSyntax is! md.EmptyBlockSyntax) {
      return false;
    }
    if (fence && parser.previousSyntax is! md.FencedCodeBlockSyntax) {
      return false;
    }
    final end = fence ? boundary.end : boundary.start + 1;
    _settled = _replaceFrom(_settled, data.substring(_start, end), live: false);
    _start = end;
    return true;
  }

  int _replaceFrom(int index, String source, {required bool live}) {
    final nodes = parseMarkdownBlocks(source);
    _blocks = [
      ..._blocks.take(index),
      for (final (offset, node) in nodes.indexed)
        _reuse(
          _blocks.elementAtOrNull(index + offset),
          node,
          openCode: live && _containsCode(node),
        ),
      if (!live) ..._blocks.skip(index + nodes.length),
    ];
    return index + nodes.length;
  }

  _MarkdownBlock _reuse(
    _MarkdownBlock? previous,
    md.Element node, {
    required bool openCode,
  }) =>
      previous != null &&
          previous.openCode == openCode &&
          sameMarkdown(previous.node, node)
      ? previous
      : widget.body._block(node, openCode: openCode);

  static bool _containsCode(md.Node node) =>
      node is md.Element &&
      (node.tag == 'pre' || (node.children?.any(_containsCode) ?? false));

  @override
  Widget build(BuildContext context) => _MarkdownColumn(
    children: [for (final block in _blocks) RepaintBoundary(child: block)],
  );
}

class _MarkdownBlock extends StatefulWidget {
  const new({
    required this.node,
    required this.selectable,
    required this.openCode,
    required this.highlighter,
  });

  final md.Element node;
  final bool selectable;
  final bool openCode;
  final ApolloCodeHighlighter? highlighter;

  @override
  State<_MarkdownBlock> createState() => _MarkdownBlockState();
}

class _MarkdownBlockState extends State<_MarkdownBlock>
    implements MarkdownBuilderDelegate {
  static final _styles = Expando<MarkdownStyleSheet>();

  final _links = <TapGestureRecognizer>[];

  @override
  void dispose() {
    _disposeLinks();
    super.dispose();
  }

  void _disposeLinks() {
    for (final link in _links) {
      link.dispose();
    }
    _links.clear();
  }

  @override
  GestureRecognizer createLink(String text, String? href, String title) {
    final link = TapGestureRecognizer()
      ..onTap = () => unawaited(ExternalLinks.openHref(context, href));
    _links.add(link);
    return link;
  }

  @override
  TextSpan formatText(MarkdownStyleSheet styleSheet, String code) =>
      TextSpan(style: styleSheet.code, text: code);

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final selectLocally =
        widget.selectable && SelectionContainer.maybeOf(context) == null;
    _disposeLinks();
    final children = MarkdownBuilder(
      delegate: this,
      selectable: selectLocally,
      styleSheet: _styleSheet(context, colors),
      imageDirectory: null,
      imageBuilder: null,
      checkboxBuilder: null,
      bulletBuilder: null,
      paddingBuilders: const {},
      fitContent: true,
      listItemCrossAxisAlignment: MarkdownListItemCrossAxisAlignment.baseline,
      contextMenuBuilder: (_, state) =>
          AdaptiveTextSelectionToolbar.editableText(editableTextState: state),
      softLineBreak: true,
      builders: {
        'pre': _CodeBlockElementBuilder(
          colors: colors,
          brightness: Theme.of(context).brightness,
          highlighter: widget.highlighter,
          streaming: widget.openCode,
          selectable: selectLocally,
        ),
      },
    ).build([widget.node]);
    if (children.length == 1) return children.single;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  static MarkdownStyleSheet _styleSheet(
    BuildContext context,
    ApolloColors colors,
  ) {
    final textScaler = MediaQuery.textScalerOf(context);
    final cached = _styles[colors];
    if (cached != null && cached.textScaler == textScaler) return cached;
    return _styles[colors] = _buildStyleSheet(colors, textScaler);
  }

  static MarkdownStyleSheet _buildStyleSheet(
    ApolloColors colors,
    TextScaler textScaler,
  ) {
    TextStyle block(TextStyle style, {double letterSpacing = 0.25}) =>
        TextStyle(
          inherit: false,
          letterSpacing: letterSpacing,
          textBaseline: TextBaseline.alphabetic,
          leadingDistribution: TextLeadingDistribution.even,
          decoration: TextDecoration.none,
        ).merge(style);

    final body = ApolloTypography.message(colors);
    final strong = ApolloTypography.body(colors)
        .copyWith(fontWeight: FontWeight.w600);
    final inlineCode = ApolloTypography.inlineCode(colors)
        .copyWith(backgroundColor: colors.sunk);

    return MarkdownStyleSheet(
      textScaler: textScaler,
      p: block(body),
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
      h1: block(
        ApolloTypography.title(
          colors,
        ).copyWith(fontSize: 24, height: 32 / 24, fontWeight: FontWeight.w700),
      ),
      h1Padding: const EdgeInsets.only(top: 12, bottom: 6),
      h2: block(
        ApolloTypography.title(
          colors,
        ).copyWith(fontSize: 20, height: 28 / 20, fontWeight: FontWeight.w700),
      ),
      h2Padding: const EdgeInsets.only(top: 12, bottom: 6),
      h3: block(
        ApolloTypography.title(colors).copyWith(
          fontSize: 17.5,
          height: 24 / 17.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      h3Padding: const EdgeInsets.only(top: 10, bottom: 4),
      h4: block(strong, letterSpacing: 0.5),
      h4Padding: EdgeInsets.zero,
      h5: block(strong.copyWith(color: colors.ink2), letterSpacing: 0.5),
      h5Padding: EdgeInsets.zero,
      h6: block(ApolloTypography.sectionLabel(colors), letterSpacing: 0.5),
      h6Padding: EdgeInsets.zero,
      code: block(inlineCode),
      codeblockDecoration: const BoxDecoration(),
      codeblockPadding: EdgeInsets.zero,
      checkbox: TextStyle(fontSize: 14, color: colors.accent),
      blockquote: block(body.copyWith(color: colors.ink2)),
      blockquotePadding: const EdgeInsets.fromLTRB(14, 8, 12, 8),
      blockquoteDecoration: BoxDecoration(
        color: colors.raise,
        border: Border(left: BorderSide(color: colors.accent, width: 3)),
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(10)),
      ),
      listBullet: block(
        body.copyWith(color: colors.ink2, fontWeight: FontWeight.w600),
      ),
      listIndent: 20,
      listBulletPadding: const EdgeInsets.only(right: 6),
      blockSpacing: ApolloMarkdownBody._blockSpacing,
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.line)),
      ),
      tableHeadAlign: TextAlign.center,
      tableHead: body.copyWith(fontSize: 14.5, fontWeight: FontWeight.w600),
      tableBody: block(body.copyWith(fontSize: 14.5)),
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
