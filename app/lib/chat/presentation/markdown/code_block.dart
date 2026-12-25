import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/presentation/markdown/catppuccin_code_theme.dart';
import 'package:apollo/chat/presentation/markdown/code_highlighter.dart';
import 'package:apollo/chat/presentation/markdown/code_lines.dart';
import 'package:apollo/chat/presentation/markdown/progressive_column.dart';
import 'package:apollo/shared/clipboard_copy_feedback.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

final class CodeBlockElementBuilder extends MarkdownElementBuilder {
  new({
    required this.colors,
    required this.brightness,
    required this.highlighter,
    required this.isOpen,
    required this.selectable,
    required this.progressive,
  });

  final ApolloColors colors;
  final Brightness brightness;
  final ApolloCodeHighlighter? highlighter;
  final bool isOpen;
  final bool selectable;
  final bool progressive;

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final extracted = _extractCodeBlock(element);
    return _CodeBlockCard(
      code: extracted.code,
      language: extracted.language,
      colors: colors,
      brightness: brightness,
      highlighter: highlighter ?? ApolloCodeHighlighter.shared,
      isOpen: isOpen,
      selectable: selectable,
      progressive: progressive,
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

class _CodeBlockCard extends StatefulWidget {
  const new({
    required this.code,
    required this.language,
    required this.colors,
    required this.brightness,
    required this.highlighter,
    required this.isOpen,
    required this.selectable,
    required this.progressive,
  });

  final String code;
  final String? language;
  final ApolloColors colors;
  final Brightness brightness;
  final ApolloCodeHighlighter highlighter;
  final bool isOpen;

  /// Whether the text handles its own selection, which can't span chunks.
  final bool selectable;
  final bool progressive;

  @override
  State<_CodeBlockCard> createState() => _CodeBlockCardState();
}

class _CodeBlockCardState extends State<_CodeBlockCard>
    with ClipboardCopyFeedbackMixin {
  static const _chunksColoredPerFrame = 2;

  final _selection = _CodeSelection();
  late Map<String, TextStyle> _theme;
  late List<CodeLines> _lines;
  HighlightedCode? _highlighted;
  Future<HighlightedCode>? _pending;
  int _plainChunks = 0;
  bool _coloringScheduled = false;
  var _chunks = <_CodeChunk>[];

  @override
  void initState() {
    super.initState();
    _selection.addListener(_scheduleColoring);
    _theme = _buildTheme();
    _lines = _split();
    _highlight();
    _updateChunks();
  }

  @override
  void didUpdateWidget(_CodeBlockCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.colors != oldWidget.colors ||
        widget.brightness != oldWidget.brightness) {
      _theme = _buildTheme();
    }
    final codeChanged = widget.code != oldWidget.code;
    if (codeChanged || widget.selectable != oldWidget.selectable) {
      _lines = _split();
    }
    if (codeChanged ||
        widget.language != oldWidget.language ||
        widget.isOpen != oldWidget.isOpen ||
        widget.highlighter != oldWidget.highlighter) {
      _highlight();
      _plainChunks = _lines.length;
      if (_highlighted != null) return _colorNext();
    }
    _updateChunks();
  }

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  Map<String, TextStyle> _buildTheme() => buildCatppuccinCodeTheme(
    brightness: widget.brightness,
    baseStyle: ApolloTypography.mono(widget.colors).copyWith(height: 20 / 13),
  );

  List<CodeLines> _split() => widget.selectable
      ? [(start: 0, text: widget.code)]
      : splitCodeLines(widget.code);

  void _highlight() {
    _highlighted = null;
    _pending = null;
    if (widget.isOpen) return;
    switch (widget.highlighter.highlight(widget.code, widget.language)) {
      case final HighlightedCode highlighted:
        _highlighted = highlighted;
      case final Future<HighlightedCode> pending:
        _pending = pending;
        unawaited(_colorWhenReady(pending));
    }
  }

  Future<void> _colorWhenReady(Future<HighlightedCode> pending) async {
    final highlighted = await pending;
    if (!mounted || pending != _pending) return;
    setState(() {
      _pending = null;
      _highlighted = highlighted;
      _plainChunks = _lines.length;
      _colorNext();
    });
  }

  bool get _hasSelection =>
      _selection.value.status == SelectionStatus.uncollapsed;

  /// Colors the chunks from the last one up. Laying them all out again in one
  /// frame would take longer than a frame lasts. Text loses its selection when
  /// it gets its colors, so selected code stays as it is.
  void _colorNext() {
    if (_highlighted?.isPlain ?? true) {
      _plainChunks = 0;
    } else if (!_hasSelection) {
      _plainChunks = math.max(0, _plainChunks - _chunksColoredPerFrame);
    }
    _updateChunks();
    _scheduleColoring();
  }

  void _scheduleColoring() {
    if (_coloringScheduled ||
        _plainChunks == 0 ||
        _highlighted == null ||
        _hasSelection) {
      return;
    }
    _coloringScheduled = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _coloringScheduled = false;
        if (mounted && _highlighted != null) setState(_colorNext);
      })
      ..ensureVisualUpdate();
  }

  void _updateChunks() {
    final highlighted = _highlighted;
    final colored = highlighted != null && !highlighted.isPlain;
    _chunks = [
      for (final (index, lines) in _lines.indexed)
        _CodeChunk(
          lines: lines,
          highlighted: colored && index >= _plainChunks ? highlighted : null,
          theme: _theme,
          selectable: widget.selectable,
        ).orSame(_chunks.elementAtOrNull(index)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final language = widget.language?.trim() ?? '';
    final chunks = widget.progressive
        ? ProgressiveColumn.chunks(children: _chunks)
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: _chunks,
          );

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
                label: language.isEmpty ? 'code' : language,
                copied: isCopied,
                colors: colors,
                onCopy: () => unawaited(copyTextWithFeedback(widget.code)),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: SelectionContainer.maybeOf(context) == null
                  ? chunks
                  : SelectionContainer(delegate: _selection, child: chunks),
            ),
          ],
        ),
      ),
    );
  }
}

class _CodeChunk extends StatelessWidget {
  const new({
    required this.lines,
    required this.highlighted,
    required this.theme,
    required this.selectable,
  });

  final CodeLines lines;
  final HighlightedCode? highlighted;
  final Map<String, TextStyle> theme;
  final bool selectable;

  /// Returns [previous] if it looks the same, so that Flutter leaves it alone.
  _CodeChunk orSame(_CodeChunk? previous) =>
      previous != null &&
          previous.lines == lines &&
          previous.highlighted == highlighted &&
          previous.theme == theme &&
          previous.selectable == selectable
      ? previous
      : this;

  @override
  Widget build(BuildContext context) {
    final span =
        highlighted?.span(
          theme,
          start: lines.start,
          end: lines.start + lines.text.length,
        ) ??
        TextSpan(text: lines.text, style: theme[plainCodeScope]);
    return selectable ? SelectableText.rich(span) : Text.rich(span);
  }
}

/// Copies the chunks of a code block as the text they were split from.
class _CodeSelection extends StaticSelectionContainerDelegate {
  @override
  SelectedContent? getSelectedContent() {
    if (currentSelectionStartIndex == -1 || currentSelectionEndIndex == -1) {
      return super.getSelectedContent();
    }
    final first = math.min(
      currentSelectionStartIndex,
      currentSelectionEndIndex,
    );
    final last = math.max(currentSelectionStartIndex, currentSelectionEndIndex);
    final chunks = selectables.sublist(first, last + 1);
    return SelectedContent(
      plainText: chunks
          .map((chunk) => chunk.getSelectedContent()?.plainText ?? '')
          .join('\n'),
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
