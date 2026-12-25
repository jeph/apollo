import 'dart:collection';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/presentation/markdown/code_block.dart';
import 'package:apollo/chat/presentation/markdown/code_highlighter.dart';
import 'package:apollo/chat/presentation/markdown/markdown_blocks.dart';
import 'package:apollo/chat/presentation/markdown/markdown_rendering.dart';
import 'package:apollo/chat/presentation/markdown/markdown_table.dart';
import 'package:apollo/chat/presentation/markdown/progressive_column.dart';
import 'package:apollo/chat/presentation/markdown/streamed_markdown.dart';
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
        streaming: streaming,
        selectable: selectable,
        openCode: openCode,
        highlighter: highlighter,
      );
}

/// Marks a list of messages that is read from the bottom up. Long messages in
/// it appear over several frames, and [retained] keeps them for the way back.
class MarkdownHistoryScope extends StatefulWidget {
  const new({required this.retained, required this.child, super.key});

  final RetainedMarkdown? retained;
  final Widget child;

  static MarkdownHistory? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MarkdownHistory>();

  @override
  State<MarkdownHistoryScope> createState() => _MarkdownHistoryScopeState();
}

class _MarkdownHistoryScopeState extends State<MarkdownHistoryScope> {
  final _streamed = LatestStreamedMarkdown();

  @override
  Widget build(BuildContext context) => MarkdownHistory(
    retained: widget.retained,
    streamed: _streamed,
    child: widget.child,
  );
}

class MarkdownHistory extends InheritedWidget {
  const new({
    required this.retained,
    required this.streamed,
    required super.child,
    super.key,
  });

  final RetainedMarkdown? retained;
  final LatestStreamedMarkdown streamed;

  @override
  bool updateShouldNotify(MarkdownHistory oldWidget) =>
      retained != oldWidget.retained || streamed != oldWidget.streamed;
}

/// The parsed text of the reply that was streamed last. The finished message
/// takes over from it.
final class LatestStreamedMarkdown {
  StreamedMarkdown? latest;
}

/// The long messages that stay built after they scroll out of view.
final class RetainedMarkdown {
  static const _capacity = 60000;
  static const _minLength = 1000;

  final _messages = LinkedHashMap<_CompletedMarkdownState, int>.identity();
  int _length = 0;

  void _add(_CompletedMarkdownState message) {
    final length = message.widget.body.data.length;
    if (length < _minLength) return;
    _remove(message);
    _messages[message] = length;
    _length += length;
    message._retain(true);
    while (_length > _capacity && _messages.length > 1) {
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

  void _parse() {
    final data = widget.body.data;
    final streamed = context
        .getInheritedWidgetOfExactType<MarkdownHistory>()
        ?.streamed
        .latest;
    final nodes = streamed != null && data.startsWith(streamed.text)
        ? (StreamedMarkdown.continuing(streamed)..grow(data)).blocks
        : parseMarkdownBlocks(data);
    _blocks = [for (final node in nodes) widget.body._block(node)];
  }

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
  var _markdown = StreamedMarkdown();
  var _blocks = <_MarkdownBlock>[];

  @override
  void initState() {
    super.initState();
    _grow();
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
      _markdown = StreamedMarkdown();
      _blocks = [];
      _grow();
    } else if (body.data.length != old.data.length) {
      _grow();
    }
  }

  void _grow() {
    _markdown.grow(widget.body.data);
    _blocks = [
      for (final (index, node) in _markdown.blocks.indexed)
        _reuse(
          _blocks.elementAtOrNull(index),
          node,
          openCode: index >= _markdown.settled && containsTag(node, 'pre'),
        ),
    ];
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

  @override
  Widget build(BuildContext context) {
    MarkdownHistoryScope.maybeOf(context)?.streamed.latest = _markdown;
    return _MarkdownColumn(
      children: [for (final block in _blocks) RepaintBoundary(child: block)],
    );
  }
}

class _MarkdownBlock extends StatefulWidget {
  const new({
    required this.node,
    required this.streaming,
    required this.selectable,
    required this.openCode,
    required this.highlighter,
  });

  final md.Element node;
  final bool streaming;
  final bool selectable;
  final bool openCode;
  final ApolloCodeHighlighter? highlighter;

  @override
  State<_MarkdownBlock> createState() => _MarkdownBlockState();
}

class _MarkdownBlockState extends State<_MarkdownBlock> with MarkdownRendering {
  static final _styles = Expando<MarkdownStyleSheet>();

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final styleSheet = _styleSheet(context, colors);
    final selectLocally =
        widget.selectable && SelectionContainer.maybeOf(context) == null;
    // Text that grows inside a streaming reply would move the text around it.
    final progressive =
        !widget.streaming && MarkdownHistoryScope.maybeOf(context) != null;
    final children = renderMarkdown(
      withOwnTables(widget.node),
      styleSheet: styleSheet,
      selectable: selectLocally,
      builders: {
        'pre': CodeBlockElementBuilder(
          colors: colors,
          brightness: Theme.of(context).brightness,
          highlighter: widget.highlighter,
          isOpen: widget.openCode,
          selectable: selectLocally,
          progressive: progressive,
        ),
        TableElementBuilder.tag: TableElementBuilder(
          styleSheet: styleSheet,
          selectable: selectLocally,
          progressive: progressive,
        ),
      },
    );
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
      tableColumnWidth: const FlexColumnWidth(),
      tableCellsPadding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 8,
      ),
      tableCellsDecoration: BoxDecoration(color: colors.raise),
      tablePadding: const EdgeInsets.symmetric(vertical: 4),
    );
  }
}
