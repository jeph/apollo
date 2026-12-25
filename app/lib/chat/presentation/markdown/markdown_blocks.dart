import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:markdown/markdown.dart' as md;

md.Document newMarkdownDocument() => md.Document(
  extensionSet: md.ExtensionSet.gitHubFlavored,
  encodeHtml: false,
);

/// Splits [source] into the blocks that can be built and laid out on their own.
/// Every item of a top-level list is its own block.
List<md.Element> parseMarkdownBlocks(String source) => [
  for (final node in newMarkdownDocument().parseLines(
    LineSplitter.split(source).toList(),
  ))
    if (node is md.Element) ..._splitList(node),
];

Iterable<md.Element> _splitList(md.Element block) sync* {
  final items = block.children;
  final ordered = block.tag == 'ol';
  if (!ordered && block.tag != 'ul' || items == null || items.length < 2) {
    yield block;
    return;
  }
  final first = int.parse(block.attributes['start'] ?? '1');
  for (final (index, item) in items.indexed) {
    yield md.Element(
      block.tag,
      [item],
      {...block.attributes, if (ordered) 'start': '${first + index}'},
    );
  }
}

bool containsTag(md.Node node, String tag) =>
    node is md.Element &&
    (node.tag == tag ||
        (node.children?.any((child) => containsTag(child, tag)) ?? false));

bool sameMarkdown(md.Node a, md.Node b) => switch ((a, b)) {
  _ when identical(a, b) => true,
  (final md.Text a, final md.Text b) => a.text == b.text,
  (final md.Element a, final md.Element b) =>
    a.tag == b.tag &&
        mapEquals(a.attributes, b.attributes) &&
        _sameChildren(a.children, b.children),
  _ => false,
};

bool _sameChildren(List<md.Node>? a, List<md.Node>? b) {
  if (a == null || b == null) return a == b;
  if (a.length != b.length) return false;
  for (var i = a.length - 1; i >= 0; i--) {
    if (!sameMarkdown(a[i], b[i])) return false;
  }
  return true;
}
