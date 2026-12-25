import 'dart:async';

import 'package:apollo/chat/presentation/external_links.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

/// Renders Markdown in a [State], which owns the links in it.
mixin MarkdownRendering<T extends StatefulWidget> on State<T>
    implements MarkdownBuilderDelegate {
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

  /// Replaces everything this state rendered before.
  List<Widget> renderMarkdown(
    md.Node node, {
    required MarkdownStyleSheet styleSheet,
    required bool selectable,
    Map<String, MarkdownElementBuilder> builders = const {},
  }) {
    _disposeLinks();
    return MarkdownBuilder(
      delegate: this,
      selectable: selectable,
      styleSheet: styleSheet,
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
      builders: builders,
    ).build([node]);
  }
}
