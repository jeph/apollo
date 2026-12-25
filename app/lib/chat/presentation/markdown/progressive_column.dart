import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// The scrolling ancestor that decides how much of a [ProgressiveColumn] has to
/// exist in the current frame.
abstract interface class ProgressiveViewport {
  /// The height that [column] must cover, measured up from its bottom edge.
  double extentNeeded(RenderProgressiveColumn column);

  void columnGrew(RenderProgressiveColumn column, double extent);

  /// Calls [RenderProgressiveColumn.resume] after this frame.
  void resumeLater(RenderProgressiveColumn column);
}

/// A column for a reversed list. It builds its children from the last one up,
/// first as far as the [ProgressiveViewport] above it needs, then a few more on
/// each following frame, so a tall column never has to fit in a single frame.
class ProgressiveColumn extends RenderObjectWidget {
  const new({
    required this.spacing,
    required this.children,
    required this.onComplete,
    super.key,
  });

  final double spacing;
  final List<Widget> children;
  final VoidCallback onComplete;

  @override
  RenderObjectElement createElement() => _ProgressiveColumnElement(this);

  @override
  RenderProgressiveColumn createRenderObject(BuildContext context) =>
      RenderProgressiveColumn(
        spacing: spacing,
        onComplete: onComplete,
        missing: children.length,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderProgressiveColumn renderObject,
  ) => renderObject
    ..spacing = spacing
    ..onComplete = onComplete;
}

class _ProgressiveColumnElement extends RenderObjectElement {
  new(ProgressiveColumn super.widget);

  late List<Element?> _children;

  @override
  RenderProgressiveColumn get renderObject =>
      super.renderObject as RenderProgressiveColumn;

  List<Widget> get _widgets => (widget as ProgressiveColumn).children;

  @override
  void mount(Element? parent, Object? newSlot) {
    super.mount(parent, newSlot);
    _children = List.filled(_widgets.length, null);
    renderObject._buildChild = _buildChild;
  }

  void _buildChild(int index) => owner!.buildScope(
    this,
    () => _children[index] = updateChild(null, _widgets[index], index),
  );

  @override
  void update(ProgressiveColumn newWidget) {
    super.update(newWidget);
    final previous = _children;
    final widgets = _widgets;
    if (previous.length != widgets.length) {
      _children = List.filled(widgets.length, null);
      renderObject._missing = 0;
    }
    final last = math.max(previous.length, widgets.length);
    for (var i = renderObject._missing; i < last; i++) {
      final child = updateChild(
        previous.elementAtOrNull(i),
        widgets.elementAtOrNull(i),
        i,
      );
      if (i < widgets.length) _children[i] = child;
    }
    renderObject.markNeedsLayout();
  }

  @override
  void visitChildren(ElementVisitor visitor) =>
      _children.nonNulls.forEach(visitor);

  @override
  void forgetChild(Element child) {
    _children[child.slot! as int] = null;
    super.forgetChild(child);
  }

  @override
  void insertRenderObjectChild(RenderBox child, int slot) {
    final before = slot == 0 ? null : _children[slot - 1]?.renderObject;
    renderObject.insert(child, after: before as RenderBox?);
  }

  @override
  void moveRenderObjectChild(RenderBox child, int oldSlot, int newSlot) =>
      throw UnsupportedError('Children keep their slots');

  @override
  void removeRenderObjectChild(RenderBox child, int slot) =>
      renderObject.remove(child);
}

class _ColumnParentData extends ContainerBoxParentData<RenderBox>;

class RenderProgressiveColumn extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ColumnParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _ColumnParentData> {
  new({
    required this._spacing,
    required this.onComplete,
    required this._missing,
  });

  /// Little enough to leave most of a frame free on a slow phone.
  static const _extentPerFrame = 240.0;

  VoidCallback onComplete;
  late ValueSetter<int> _buildChild;
  int _missing;
  bool _resuming = false;
  bool _completed = false;
  double? _laidOutWidth;

  double get spacing => _spacing;
  double _spacing;
  set spacing(double value) {
    if (value == _spacing) return;
    _spacing = value;
    markNeedsLayout();
  }

  void resume() {
    _resuming = true;
    markNeedsLayout();
  }

  ProgressiveViewport? get _viewport {
    var ancestor = parent;
    while (ancestor != null && ancestor is! ProgressiveViewport) {
      ancestor = ancestor.parent;
    }
    return ancestor as ProgressiveViewport?;
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ColumnParentData) {
      child.parentData = _ColumnParentData();
    }
  }

  @override
  void performLayout() {
    final childConstraints = BoxConstraints(maxWidth: constraints.maxWidth);
    var extent = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      child.layout(childConstraints, parentUsesSize: true);
      extent += child.size.height + spacing;
    }
    if (_missing > 0) extent = _addMissing(extent, childConstraints);
    if (_missing == 0 && !_completed) {
      _completed = true;
      SchedulerBinding.instance.addPostFrameCallback((_) => onComplete());
    }
    _laidOutWidth = constraints.maxWidth;

    var width = 0.0;
    var top = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      (child.parentData! as _ColumnParentData).offset = Offset(0, top);
      top += child.size.height + spacing;
      width = math.max(width, child.size.width);
    }
    size = constraints.constrain(Size(width, math.max(0, extent - spacing)));
  }

  double _addMissing(double current, BoxConstraints childConstraints) {
    final viewport = _viewport;
    final needed = viewport?.extentNeeded(this) ?? double.infinity;
    final rewrapped =
        _laidOutWidth != null && _laidOutWidth != constraints.maxWidth;
    final target = _resuming && !rewrapped
        ? math.max(needed, current + _extentPerFrame)
        : needed;
    _resuming = false;
    var extent = current;
    while (_missing > 0 && (childCount == 0 || extent < target)) {
      invokeLayoutCallback<BoxConstraints>((_) => _buildChild(--_missing));
      firstChild!.layout(childConstraints, parentUsesSize: true);
      extent += firstChild!.size.height + spacing;
    }
    if (current > 0 && extent > current) {
      viewport?.columnGrew(this, extent - current);
    }
    if (_missing > 0) viewport?.resumeLater(this);
    return extent;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
