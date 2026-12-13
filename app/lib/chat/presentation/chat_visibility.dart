import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

final class ChatVisibility {
  new(this._send);

  final void Function({
    required String? conversationId,
    required Set<String> previews,
  })
  _send;
  final _rows = <Object, ({String id, bool bubble})>{};
  String? _primary;
  String? _overlay;
  bool _expanded = false;
  bool _foreground = false;
  String? _sent;
  Set<String> _previews = const {};
  bool _scheduled = false;

  void primary(String? id, {required bool foreground}) {
    if (_primary == id && _foreground == foreground) return;
    _primary = id;
    _foreground = foreground;
    _schedule();
  }

  void overlay(String? id, {required bool expanded}) {
    if (_overlay == id && _expanded == expanded) return;
    _overlay = id;
    _expanded = expanded;
    _schedule();
  }

  void _row(Object owner, String? id, {required bool bubble}) {
    if (id == null) {
      if (_rows.remove(owner) == null) return;
    } else {
      final row = (id: id, bubble: bubble);
      if (_rows[owner] == row) return;
      _rows[owner] = row;
    }
    _schedule();
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    scheduleMicrotask(_publish);
  }

  void _publish() {
    _scheduled = false;
    final selected = !_foreground
        ? null
        : _expanded
        ? _overlay
        : _primary;
    final previews = <String>{
      if (_foreground)
        for (final row in _rows.values)
          if (row.bubble == _expanded && row.id != selected) row.id,
    };
    if (_sent == selected && setEquals(_previews, previews)) return;
    _sent = selected;
    _previews = previews;
    _send(conversationId: selected, previews: previews);
  }
}

class PreviewVisibility extends StatefulWidget {
  const new({
    required this.visibility,
    required this.conversationId,
    required this.bubble,
    required this.child,
    super.key,
  });

  final ChatVisibility visibility;
  final String conversationId;
  final bool bubble;
  final Widget child;

  @override
  State<PreviewVisibility> createState() => _PreviewVisibilityState();
}

class _PreviewVisibilityState extends State<PreviewVisibility> {
  ScrollPosition? _position;
  bool _current = false;
  bool _scheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _current = ModalRoute.isCurrentOf(context) ?? true;
    _position?.removeListener(_schedule);
    _position = Scrollable.of(context).position..addListener(_schedule);
    _schedule();
  }

  @override
  void didUpdateWidget(PreviewVisibility oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visibility != widget.visibility) {
      oldWidget.visibility._row(this, null, bubble: oldWidget.bubble);
    }
    _schedule();
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      final box = context.findRenderObject()! as RenderBox;
      final viewport = RenderAbstractViewport.of(box);
      final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      final visible =
          _current &&
          top < _position!.viewportDimension &&
          top + box.size.height > 0;
      widget.visibility._row(
        this,
        visible ? widget.conversationId : null,
        bubble: widget.bubble,
      );
    });
  }

  @override
  void dispose() {
    _position?.removeListener(_schedule);
    widget.visibility._row(this, null, bubble: widget.bubble);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
