import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// What a [SmoothHeight] can wait for before it follows its child again.
enum HeightHold {
  keyboard,
  content,

  /// The child shows something already and is likely to grow. Until then, the
  /// height can grow with it but not shrink.
  moreContent,
}

/// Follows the height of its child softly, without rebuilding the child.
///
/// Unlike [AnimatedSize], it keeps its speed when the child changes again
/// halfway, as a streaming reply does.
class SmoothHeight extends StatefulWidget {
  const new({
    required this.alignment,
    required this.child,
    this.subject,
    this.held,
    super.key,
  });

  final Alignment alignment;

  /// What the child shows. The height changes quickly to that of another one.
  final Object? subject;

  /// Keeps the height until this is null again.
  final HeightHold? held;
  final Widget child;

  @override
  State<SmoothHeight> createState() => _SmoothHeightState();
}

class _SmoothHeightState extends State<SmoothHeight>
    with SingleTickerProviderStateMixin {
  late final _height = AnimationController.unbounded(vsync: this);

  @override
  void dispose() {
    _height.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _SmoothHeightBox(
    height: _height,
    animate: !MediaQuery.disableAnimationsOf(context),
    alignment: widget.alignment,
    subject: widget.subject,
    held: widget.held,
    child: widget.child,
  );
}

class _SmoothHeightBox extends SingleChildRenderObjectWidget {
  const new({
    required this.height,
    required this.animate,
    required this.alignment,
    required this.subject,
    required this.held,
    required super.child,
  });

  final AnimationController height;
  final bool animate;
  final Alignment alignment;
  final Object? subject;
  final HeightHold? held;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSmoothHeight(
    height,
    animate: animate,
    alignment: alignment,
    subject: subject,
    held: held,
  );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSmoothHeight renderObject,
  ) => renderObject
    ..animate = animate
    ..alignment = alignment
    ..subject = subject
    ..held = held;
}

class _RenderSmoothHeight extends RenderAligningShiftedBox {
  new(
    this._height, {
    required this.animate,
    required super.alignment,
    required this._subject,
    required this._held,
  }) : super(textDirection: null);

  static const _softRate = 16.0;

  // These are at full speed from the start, the first like the keyboard that
  // the height waited for.
  static const _keyboardRate = 20.0;
  static const _switchRate = 28.0;
  static const _tolerance = Tolerance(distance: 0.3, velocity: 10);

  static SpringDescription _springOf(double rate) =>
      SpringDescription.withDampingRatio(mass: 1, stiffness: rate * rate);

  final AnimationController _height;
  final LayerHandle<ClipRectLayer> _clip = LayerHandle();
  bool animate;
  double? _target;
  double? _width;
  bool _full = false;
  Object? _subject;
  HeightHold? _held;
  bool _waitedForKeyboard = false;
  bool _switched = false;

  Object? get subject => _subject;
  set subject(Object? subject) {
    if (_subject == subject) return;
    _subject = subject;
    _switched = true;
    markNeedsLayout();
  }

  HeightHold? get held => _held;
  set held(HeightHold? held) {
    if (_held == held) return;
    _held = held;
    markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _height.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _height.removeListener(markNeedsLayout);
    super.detach();
  }

  @override
  void performLayout() {
    final child = this.child!..layout(constraints, parentUsesSize: true);
    final mayGrow = _held == HeightHold.moreContent;
    if (_held case final held? when !mayGrow && _target != null) {
      _height.stop();
      _waitedForKeyboard |= held == HeightHold.keyboard;
      size = constraints.constrain(Size(child.size.width, size.height));
      _target = size.height;
      alignChild();
      return;
    }
    final target = mayGrow
        ? constraints.constrainHeight(math.max(child.size.height, _target ?? 0))
        : child.size.height;
    final full = target >= constraints.maxHeight;
    if (!animate || _width != constraints.maxWidth || (full && _full)) {
      _height.stop();
    } else if (_target != target) {
      final start = _height.isAnimating
          ? constraints.constrainHeight(_height.value)
          : size.height;
      final fullSpeedRate = _waitedForKeyboard
          ? _keyboardRate
          : _switched
          ? _switchRate
          : null;
      _height.animateWith(
        SpringSimulation(
          _springOf(fullSpeedRate ?? _softRate),
          start,
          target,
          fullSpeedRate == null
              ? _height.velocity
              : (target - start) * fullSpeedRate,
          tolerance: _tolerance,
          snapToEnd: true,
        ),
      );
    }
    size = constraints.constrain(
      Size(child.size.width, _height.isAnimating ? _height.value : target),
    );
    _target = target;
    _waitedForKeyboard = false;
    _switched &= mayGrow;
    _width = constraints.maxWidth;
    _full = full && size.height >= constraints.maxHeight;
    alignChild();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child!.size.height <= size.height) {
      _clip.layer = null;
      super.paint(context, offset);
      return;
    }
    _clip.layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      super.paint,
      oldLayer: _clip.layer,
    );
  }

  @override
  Rect? describeApproximatePaintClip(RenderObject child) => Offset.zero & size;

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }
}
