import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Follows the height of its child softly, without rebuilding the child.
///
/// Unlike [AnimatedSize], it keeps its speed when the child changes again
/// halfway, as a streaming reply does.
class SmoothHeight extends StatefulWidget {
  const new({required this.alignment, required this.child, super.key});

  final Alignment alignment;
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
    child: widget.child,
  );
}

class _SmoothHeightBox extends SingleChildRenderObjectWidget {
  const new({
    required this.height,
    required this.animate,
    required this.alignment,
    required super.child,
  });

  final AnimationController height;
  final bool animate;
  final Alignment alignment;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSmoothHeight(height, animate: animate, alignment: alignment);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSmoothHeight renderObject,
  ) => renderObject
    ..animate = animate
    ..alignment = alignment;
}

class _RenderSmoothHeight extends RenderAligningShiftedBox {
  new(this._height, {required this.animate, required super.alignment})
    : super(textDirection: null);

  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 256,
  );
  static const _tolerance = Tolerance(distance: 0.3, velocity: 10);

  final AnimationController _height;
  final LayerHandle<ClipRectLayer> _clip = LayerHandle();
  bool animate;
  double? _target;
  double? _width;
  bool _full = false;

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
    final target = child.size.height;
    final full = target >= constraints.maxHeight;
    if (!animate || _width != constraints.maxWidth || (full && _full)) {
      _height.stop();
    } else if (_target != target) {
      _height.animateWith(
        SpringSimulation(
          _spring,
          _height.isAnimating
              ? constraints.constrainHeight(_height.value)
              : size.height,
          target,
          _height.velocity,
          tolerance: _tolerance,
          snapToEnd: true,
        ),
      );
    }
    size = constraints.constrain(
      Size(child.size.width, _height.isAnimating ? _height.value : target),
    );
    _target = target;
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
