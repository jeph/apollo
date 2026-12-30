import 'dart:math' as math;

import 'package:apollo/chat/presentation/markdown/markdown_blocks.dart';
import 'package:apollo/chat/presentation/markdown/markdown_rendering.dart';
import 'package:apollo/chat/presentation/markdown/progressive_column.dart';
import 'package:apollo/chat/presentation/markdown/table_columns.dart';
import 'package:apollo/chat/presentation/markdown/table_selection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

/// Lets [TableElementBuilder] build the tables in [node]. `MarkdownBuilder`
/// ignores a builder for tables, but not one for the plain tag of [_TableNode].
md.Node withOwnTables(md.Node node) => switch (node) {
  md.Element(tag: 'table') => _TableNode(node),
  md.Element(:final tag, :final children?, :final attributes)
      when _tableParents.contains(tag) =>
    md.Element(tag, children.map(withOwnTables).toList(), attributes),
  _ => node,
};

const Set<String> _tableParents = {
  'ul',
  'ol',
  'li',
  'blockquote',
  _TableNode.plainTag,
};

final class _TableNode(md.Element table) extends md.Element {
  this : super(plainTag, const []);

  static const String plainTag = 'section';

  final List<List<md.Element>> rows = [
    for (final section in table.children!)
      for (final row in (section as md.Element).children!)
        (row as md.Element).children!.cast<md.Element>(),
  ];
}

final class TableElementBuilder({
  required final MarkdownStyleSheet styleSheet,
  required final bool selectable,
  required final bool progressive,
}) extends MarkdownElementBuilder {
  static const String tag = _TableNode.plainTag;

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) => element is _TableNode
      ? _MarkdownTable(
          rows: element.rows,
          styleSheet: styleSheet,
          selectable: selectable,
          progressive: progressive,
        )
      : null;
}

class const _MarkdownTable({
  required final List<List<md.Element>> rows,
  required final MarkdownStyleSheet styleSheet,
  required final bool selectable,
  required final bool progressive,
}) extends StatefulWidget {
  @override
  State<_MarkdownTable> createState() => _MarkdownTableState();
}

class _MarkdownTableState() extends State<_MarkdownTable> {
  static const _maxRowsAtOnce = 12;
  static const _cellsPerChunk = 12;

  final _controller = ScrollController();
  final _selection = TableSelection();
  var _cells = <List<_TableCell>>[];

  // An image has no width until it is loaded, so its column can't be measured.
  bool get _isProgressive =>
      widget.progressive &&
      widget.rows.length > _maxRowsAtOnce &&
      !widget.rows.any((row) => row.any((cell) => containsTag(cell, 'img')));

  @override
  void dispose() {
    _controller.dispose();
    _selection.dispose();
    super.dispose();
  }

  _TableCell _cell(int row, int column) => _TableCell(
    row: row,
    column: column,
    node: widget.rows[row][column],
    styleSheet: widget.styleSheet,
    selectable: widget.selectable,
  );

  Widget _buildAtOnce() {
    _cells = [
      for (final (row, nodes) in widget.rows.indexed)
        [
          for (var column = 0; column < nodes.length; column++)
            _cell(
              row,
              column,
            ).orSame(_cells.elementAtOrNull(row)?.elementAtOrNull(column)),
        ],
    ];
    return Table(
      defaultColumnWidth: const IntrinsicColumnWidth(),
      defaultVerticalAlignment: widget.styleSheet.tableVerticalAlignment,
      border: widget.styleSheet.tableBorder,
      children: [
        for (final (row, cells) in _cells.indexed)
          TableRow(
            decoration: _rowDecoration(row, widget.styleSheet),
            children: [for (final cell in cells) TableCell(child: cell)],
          ),
      ],
    );
  }

  Widget _buildProgressively() {
    final border = widget.styleSheet.tableBorder!;
    final columnWidths = measureTableColumns(
      widget.rows,
      widget.styleSheet,
      Directionality.of(context),
    );
    final rowsPerChunk = math.max(1, _cellsPerChunk ~/ columnWidths.length);
    _FixedTableRow row(int index) => _FixedTableRow(
      index: index,
      cells: [
        for (var column = 0; column < widget.rows[index].length; column++)
          _cell(index, column),
      ],
      columnWidths: columnWidths,
      styleSheet: widget.styleSheet,
    );
    final table = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border.fromBorderSide(border.top),
        borderRadius: border.borderRadius,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          row(0),
          ProgressiveColumn.chunks(
            children: [
              for (var i = 1; i < widget.rows.length; i += rowsPerChunk)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (
                      var j = i;
                      j < math.min(i + rowsPerChunk, widget.rows.length);
                      j++
                    )
                      row(j),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
    return Semantics(
      role: SemanticsRole.table,
      container: true,
      explicitChildNodes: true,
      child: table,
    );
  }

  @override
  Widget build(BuildContext context) {
    final table = ClipRRect(
      borderRadius: widget.styleSheet.tableBorder!.borderRadius,
      child: _isProgressive ? _buildProgressively() : _buildAtOnce(),
    );
    return Scrollbar(
      controller: _controller,
      child: SingleChildScrollView(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        padding: widget.styleSheet.tablePadding,
        child: SelectionContainer.maybeOf(context) == null
            ? table
            : SelectionContainer(delegate: _selection, child: table),
      ),
    );
  }
}

Decoration? _rowDecoration(int row, MarkdownStyleSheet styleSheet) =>
    row.isEven ? styleSheet.tableCellsDecoration : null;

/// A row that looks like one of a [Table], but can be built on its own.
class const _FixedTableRow({
  required final int index,
  required final List<_TableCell> cells,
  required final List<double> columnWidths,
  required final MarkdownStyleSheet styleSheet,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Semantics(
    role: SemanticsRole.row,
    container: true,
    explicitChildNodes: true,
    child: CustomPaint(
      foregroundPainter: _RowLines(
        border: styleSheet.tableBorder!,
        columnWidths: columnWidths,
        isFirst: index == 0,
      ),
      child: DecoratedBox(
        decoration: _rowDecoration(index, styleSheet) ?? const BoxDecoration(),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (column, cell) in cells.indexed)
              SizedBox(
                width: columnWidths[column],
                child: Semantics(role: SemanticsRole.cell, child: cell),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Paints the lines between the cells of a row and above it.
class const _RowLines({
  required final TableBorder border,
  required final List<double> columnWidths,
  required final bool isFirst,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final columns = <double>[];
    var left = 0.0;
    for (final width in columnWidths.take(columnWidths.length - 1)) {
      columns.add(left += width);
    }
    TableBorder(
      horizontalInside: border.horizontalInside,
      verticalInside: border.verticalInside,
    ).paint(
      canvas,
      Offset.zero & size,
      rows: [if (!isFirst) 0],
      columns: columns,
    );
  }

  @override
  bool shouldRepaint(_RowLines oldDelegate) =>
      border != oldDelegate.border ||
      isFirst != oldDelegate.isFirst ||
      !listEquals(columnWidths, oldDelegate.columnWidths);
}

class const _TableCell({
  required final int row,
  required final int column,
  required final md.Element node,
  required final MarkdownStyleSheet styleSheet,
  required final bool selectable,
}) extends StatefulWidget {
  /// Returns [previous] if it looks the same, so that Flutter leaves it alone.
  _TableCell orSame(_TableCell? previous) =>
      previous != null &&
          previous.styleSheet == styleSheet &&
          previous.selectable == selectable &&
          sameMarkdown(previous.node, node)
      ? previous
      : this;

  @override
  State<_TableCell> createState() => _TableCellState();
}

class _TableCellState() extends State<_TableCell> with MarkdownRendering {
  /// Renders a table with only this cell and takes the cell out of it.
  @override
  Widget build(BuildContext context) {
    // MarkdownBuilder adds an empty text to an empty cell.
    final cell = md.Element(widget.node.tag, [
      ...widget.node.children!,
    ], widget.node.attributes);
    final rendered = renderMarkdown(
      md.Element('table', [
        md.Element('tr', [cell]),
      ]),
      styleSheet: widget.styleSheet,
      selectable: widget.selectable,
    );
    final table = (rendered.single as ClipRRect).child! as Table;
    return TableCellSelection(
      row: widget.row,
      column: widget.column,
      child: (table.children.single.children.single as TableCell).child,
    );
  }
}
