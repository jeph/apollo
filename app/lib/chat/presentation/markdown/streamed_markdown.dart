import 'dart:convert';
import 'dart:math' as math;

import 'package:apollo/chat/presentation/markdown/markdown_blocks.dart';
import 'package:markdown/markdown.dart' as md;

/// A top-level table that ends with the text, with the rows that can't change
/// anymore and the offset after them.
typedef _OpenTable = ({String head, List<md.Node> rows, int end});

/// Parses text that grows at its end without starting over each time.
final class StreamedMarkdown {
  new();

  new continuing(StreamedMarkdown other)
    : _text = other._text,
      _blocks = other._blocks,
      _settled = other._settled,
      _start = other._start,
      _hasDefinitions = other._hasDefinitions,
      _openTable = other._openTable;

  static final _boundary = RegExp(
    r'\n\r?\n(?=\S)|^( {0,3}(?:`{3,}|~{3,})[ \t]*)\r?\n',
    multiLine: true,
  );

  /// Matches more than the parser does, which only costs a full parse.
  static final _referenceDefinition = RegExp(
    r'^[ \t>*+\-.)\d]*(?:\[[ xX]\][ \t]+)?\[(?:\\.|[^\]\\])+\]:',
    multiLine: true,
  );

  String _text = '';
  List<md.Element> _blocks = const [];
  int _settled = 0;
  int _start = 0;
  bool _hasDefinitions = false;
  _OpenTable? _openTable;

  String get text => _text;

  List<md.Element> get blocks => _blocks;

  /// The number of [blocks] that more text can't change.
  int get settled => _settled;

  /// Adds the end of [text], which has to start with the previous text.
  void grow(String text) {
    final previousLength = _text.length;
    _text = text;
    _settleFinished(previousLength);
    _blocks = [..._blocks.take(_settled), ..._parseOpenBlocks()];
  }

  void _settleFinished(int previousLength) {
    if (_hasDefinitions) return;
    final lineStart = previousLength <= 0
        ? 0
        : _text.lastIndexOf('\n', previousLength - 1) + 1;
    // Link and footnote definitions can change any earlier block.
    if (_text.contains(']:', lineStart) &&
        _referenceDefinition.hasMatch(_text.substring(_start))) {
      _hasDefinitions = true;
      _settled = 0;
      _start = 0;
      _openTable = null;
      return;
    }

    final from = math.max(_start, math.min(lineStart, previousLength - 3));
    RegExpMatch? previous;
    RegExpMatch? last;
    for (final candidate in _boundary.allMatches(_text, from)) {
      previous = last;
      last = candidate;
    }
    if (last == null || _settle(last)) return;
    if (previous != null) _settle(previous);
  }

  bool _settle(RegExpMatch boundary) {
    // An open fence consumes the extra blank line. A closed top-level fence
    // leaves it for the parser to recognize as a separate empty block.
    final fence = boundary[1] != null;
    final lines = LineSplitter.split(_text, _start, boundary.end);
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
    final settled = parseMarkdownBlocks(_text.substring(_start, end));
    _blocks = [..._blocks.take(_settled), ...settled];
    _settled = _blocks.length;
    _start = end;
    _openTable = null;
    return true;
  }

  List<md.Element> _parseOpenBlocks() {
    final table = _openTable;
    if (table == null) {
      final blocks = parseMarkdownBlocks(_text.substring(_start));
      _openTable = _findOpenTable(blocks);
      return blocks;
    }
    final [open, ...next] = parseMarkdownBlocks(
      table.head + _text.substring(table.end),
    );
    final blocks = [
      _table(open.children!.first, [...table.rows, ..._rowsOf(open)]),
      ...next,
    ];
    _openTable = _findOpenTable(blocks);
    return blocks;
  }

  _OpenTable? _findOpenTable(List<md.Element> blocks) {
    if (_hasDefinitions || blocks.length != 1) return null;
    final table = blocks.single;
    if (table.tag != 'table') return null;
    final lastLine = _text.lastIndexOf('\n');
    if (lastLine < 1) return null;
    final open = _openTable ?? _tableHead();
    if (open == null) return null;
    final (:head, rows: known, end: knownEnd) = open;
    // A line of hyphens below it turns the last finished row into a new head.
    final end = _text.lastIndexOf('\n', lastLine - 1) + 1;
    if (end < knownEnd) return null;
    final finished =
        known.length + '\n'.allMatches(_text.substring(knownEnd, end)).length;
    final rows = _rowsOf(table);
    // Fewer rows than lines means that the table ended before the text did.
    if (rows.length < finished) return null;
    return (head: head, rows: rows.sublist(0, finished), end: end);
  }

  /// The first two lines of the open text, unless they are something else, such
  /// as HTML above the table.
  _OpenTable? _tableHead() {
    final first = _text.indexOf(RegExp(r'\S'), _start);
    final end = _lineEnd(_lineEnd(first));
    final head = _text.substring(_start, end);
    return switch (parseMarkdownBlocks(head)) {
      [md.Element(tag: 'table', children: [_])] => (
        head: head,
        rows: const [],
        end: end,
      ),
      _ => null,
    };
  }

  int _lineEnd(int offset) {
    final end = _text.indexOf('\n', offset);
    return end == -1 ? _text.length : end + 1;
  }

  static List<md.Node> _rowsOf(md.Element table) =>
      (table.children!.elementAtOrNull(1) as md.Element?)?.children ?? const [];

  static md.Element _table(md.Node head, List<md.Node> rows) => md.Element(
    'table',
    [head, if (rows.isNotEmpty) md.Element('tbody', rows)],
  );
}
