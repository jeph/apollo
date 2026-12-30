import 'dart:collection';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Copies the cells of a table with tabs between them and a line for each row.
class TableSelection() extends StaticSelectionContainerDelegate {
  final _positions = <Selectable, ({int row, int column})>{};

  @override
  void remove(Selectable selectable) {
    _positions.remove(selectable);
    super.remove(selectable);
  }

  @override
  SelectedContent? getSelectedContent() {
    final rows = SplayTreeMap<int, SplayTreeMap<int, String>>();
    for (final selectable in selectables) {
      final text = selectable.getSelectedContent()?.plainText ?? '';
      if (text.isEmpty) continue;
      final (:row, :column) = _positions[selectable]!;
      (rows[row] ??= SplayTreeMap()).update(
        column,
        (start) => start + text,
        ifAbsent: () => text,
      );
    }
    if (rows.isEmpty) return null;
    final firstColumn = rows.length == 1 ? rows.values.single.firstKey()! : 0;
    return SelectedContent(
      plainText: [
        for (var row = rows.firstKey()!; row <= rows.lastKey()!; row++)
          _rowText(rows[row], firstColumn),
      ].join('\n'),
    );
  }

  static String _rowText(SplayTreeMap<int, String>? cells, int firstColumn) => [
    if (cells != null)
      for (var column = firstColumn; column <= cells.lastKey()!; column++)
        cells[column] ?? '',
  ].join('\t');
}

/// Tells the [TableSelection] around it which cell the text in [child] is in.
class const TableCellSelection({
  required final int row,
  required final int column,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final selection = SelectionContainer.maybeOf(context);
    if (selection is! TableSelection) return child;
    return SelectionRegistrarScope(
      registrar: _CellRegistrar(selection, row, column),
      child: child,
    );
  }
}

@immutable
final class const _CellRegistrar(
  final TableSelection selection,
  final int row,
  final int column,
) implements SelectionRegistrar {
  @override
  void add(Selectable selectable) {
    selection._positions[selectable] = (row: row, column: column);
    selection.add(selectable);
  }

  @override
  void remove(Selectable selectable) => selection.remove(selectable);

  @override
  bool operator ==(Object other) =>
      other is _CellRegistrar &&
      selection == other.selection &&
      row == other.row &&
      column == other.column;

  @override
  int get hashCode => Object.hash(selection, row, column);
}
