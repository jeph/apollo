import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// The ancestor that decides how much of a [ProgressiveColumn] has to exist in
/// the current frame: a list, or a column with this one somewhere inside it.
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
/// A child that contains another [ProgressiveColumn] is finished before the
/// children above it are built.
class ProgressiveColumn extends RenderObjectWidget {
  const new({
    required this.children,
    required this.spacing,
    required VoidCallback this.onComplete,
    super.key,
  }) : _extentPerFrame = _replyExtentPerFrame;

  /// For children that each are as much work as one frame allows, so it adds
  /// them one by one.
  const new chunks({required this.children, super.key})
    : spacing = 0,
      onComplete = null,
      _extentPerFrame = 1;

  /// Little enough to leave most of a frame free on a slow phone.
  static const _replyExtentPerFrame = 240.0;

  final double _extentPerFrame;
  final double spacing;
  final List<Widget> children;
  final VoidCallback? onComplete;

  @override
  RenderObjectElement createElement() => _ProgressiveColumnElement(this);

  @override
  RenderProgressiveColumn createRenderObject(BuildContext context) =>
      RenderProgressiveColumn(
        extentPerFrame: _extentPerFrame,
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
        RenderBoxContainerDefaultsMixin<RenderBox, _ColumnParentData>
    implements ProgressiveViewport {
  new({
    required this._extentPerFrame,
    required this._spacing,
    required this.onComplete,
    required this._missing,
  });

  final double _extentPerFrame;
  VoidCallback? onComplete;
  late ValueSetter<int> _buildChild;
  final _filling = <RenderProgressiveColumn>{};
  int _missing;
  bool _resuming = false;
  bool _completed = false;
  double? _laidOutWidth;
  double _extent = 0;
  double _growthInside = 0;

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

  // During layout, [_extent] only covers the children below the current one. A
  // column inside that child isn't allowed to read their sizes itself.
  @override
  double extentNeeded(RenderProgressiveColumn column) =>
      (_viewport?.extentNeeded(this) ?? double.infinity) - _extent;

  @override
  void columnGrew(RenderProgressiveColumn column, double extent) {
    _growthInside += extent;
    _viewport?.columnGrew(this, extent);
  }

  @override
  void resumeLater(RenderProgressiveColumn column) => _filling.add(column);

  bool get _rewrapped =>
      _laidOutWidth != null && _laidOutWidth != constraints.maxWidth;

  void _refill() {
    if (_filling.isEmpty) return;
    final columns = _filling.where((column) => column.attached).toList();
    _filling.clear();
    invokeLayoutCallback<BoxConstraints>((_) {
      for (final column in columns) {
        column.markNeedsLayout();
      }
      if (_resuming && !_rewrapped) columns.lastOrNull?.resume();
    });
  }

  @override
  void performLayout() {
    final childConstraints = BoxConstraints(maxWidth: constraints.maxWidth);
    _refill();
    _extent = 0;
    _growthInside = 0;
    for (var child = lastChild; child != null; child = childBefore(child)) {
      _layoutNext(child, childConstraints);
    }
    if (_missing > 0) _addMissing(childConstraints);
    _resuming = false;
    _laidOutWidth = constraints.maxWidth;
    if (_missing > 0 || _filling.isNotEmpty) {
      _viewport?.resumeLater(this);
    } else if (!_completed) {
      _completed = true;
      SchedulerBinding.instance.addPostFrameCallback((_) => onComplete?.call());
    }

    var width = 0.0;
    var top = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      (child.parentData! as _ColumnParentData).offset = Offset(0, top);
      top += child.size.height + spacing;
      width = math.max(width, child.size.width);
    }
    size = constraints.constrain(Size(width, math.max(0, _extent - spacing)));
  }

  void _layoutNext(RenderBox child, BoxConstraints childConstraints) {
    child.layout(childConstraints, parentUsesSize: true);
    _extent += child.size.height + spacing;
  }

  void _addMissing(BoxConstraints childConstraints) {
    final viewport = _viewport;
    final needed = viewport?.extentNeeded(this) ?? double.infinity;
    final previous = _extent;
    final target = _resuming && !_rewrapped
        ? previous - _growthInside + _extentPerFrame
        : 0.0;
    while (_missing > 0 &&
        (childCount == 0 ||
            _extent < needed ||
            _filling.isEmpty && _extent < target)) {
      invokeLayoutCallback<BoxConstraints>((_) => _buildChild(--_missing));
      _layoutNext(firstChild!, childConstraints);
    }
    if (previous > 0 && _extent > previous) {
      viewport?.columnGrew(this, _extent - previous);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}
