import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;

/// Laying out every cell of a long table takes much longer than a frame, so
/// only the cells that look widest are measured in each column.
const _measuredCells = 64;

const _apparentWidth = 18;
const _apparentCjkWidth = 29;
const _apparentCodeWidth = 15;

/// Roughly how wide each ASCII character of the body font is.
final _apparentWidths = Uint8List.fromList([
  for (var unit = 0; unit < 128; unit++)
    switch (String.fromCharCode(unit)) {
      final char when " !'(),.:;I[]ijl{|}".contains(char) => 8,
      final char when r'"-/1J\`frt'.contains(char) => 11,
      final char when '*7?LTcsvxyz'.contains(char) => 15,
      final char when '#&0DGHNOQU'.contains(char) => 22,
      final char when '%@MWmw'.contains(char) => 26,
      _ => _apparentWidth,
    },
]);

/// The column widths that fit the text of [rows]. A cell that is wider than it
/// looks breaks into another line.
List<double> measureTableColumns(
  List<List<md.Element>> rows,
  MarkdownStyleSheet styleSheet,
  TextDirection textDirection,
) => [
  for (var column = 0; column < rows.first.length; column++)
    styleSheet.tableCellsPadding!.horizontal +
        _widestText(
          rows.first[column],
          [for (final row in rows.skip(1)) row[column]],
          styleSheet,
          textDirection,
        ),
];

double _widestText(
  md.Element header,
  List<md.Element> cells,
  MarkdownStyleSheet styleSheet,
  TextDirection textDirection,
) {
  final widths = [for (final cell in cells) _apparentWidthOf(cell)];
  final widest = List.generate(cells.length, (index) => index)
    ..sort((a, b) => widths[b].compareTo(widths[a]));
  final painter = TextPainter(
    text: TextSpan(
      style: styleSheet.tableBody,
      children: [
        _span(header, styleSheet),
        for (final index in widest.take(_measuredCells)) ...[
          const TextSpan(text: '\n'),
          _span(cells[index], styleSheet),
        ],
      ],
    ),
    textDirection: textDirection,
    textScaler: styleSheet.textScaler!,
  )..layout();
  final width = painter.maxIntrinsicWidth;
  painter.dispose();
  return width;
}

TextSpan _span(md.Node node, MarkdownStyleSheet styleSheet) => switch (node) {
  md.Element(:final tag, :final children?) => TextSpan(
    style: styleSheet.styles[tag],
    children: [for (final child in children) _span(child, styleSheet)],
  ),
  _ => TextSpan(text: node.textContent),
};

int _apparentWidthOf(md.Node node) => switch (node) {
  md.Element(tag: 'code') => node.textContent.length * _apparentCodeWidth,
  md.Element(:final children?) => children.fold(
    0,
    (width, child) => width + _apparentWidthOf(child),
  ),
  _ => node.textContent.codeUnits.fold(
    0,
    (width, unit) => width + _apparentUnitWidth(unit),
  ),
};

int _apparentUnitWidth(int unit) => switch (unit) {
  < 128 => _apparentWidths[unit],
  >= 0x1100 && < 0xD800 => _apparentCjkWidth,
  _ => _apparentWidth,
};
