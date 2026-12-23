import 'dart:async';
import 'dart:ui' as ui;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/chat/presentation/chat_top_bar.dart';
import 'package:apollo/chat/presentation/chat_workspace.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

typedef _Snapshot = ({ui.Image image, double pixelRatio, Size size});

class SidebarReflow extends StatefulWidget {
  const new({
    required this.sidebarOpen,
    required this.width,
    required this.child,
    super.key,
  });

  final bool? sidebarOpen;
  final double width;
  final Widget child;

  @override
  State<SidebarReflow> createState() => _SidebarReflowState();
}

class _SidebarReflowState extends State<SidebarReflow>
    with SingleTickerProviderStateMixin {
  final GlobalKey _boundary = GlobalKey();
  late final _progress = AnimationController(
    vsync: this,
    duration: ChatWorkspace.sidebarDuration,
    value: 1,
  );
  late final Animation<double> _fadeOut = ReverseAnimation(
    _progress.drive(CurveTween(curve: Curves.easeInOutCubic)),
  );
  _Snapshot? _previous;

  @override
  void didUpdateWidget(SidebarReflow oldWidget) {
    super.didUpdateWidget(oldWidget);
    final toggled =
        widget.sidebarOpen != null &&
        oldWidget.sidebarOpen != null &&
        widget.sidebarOpen != oldWidget.sidebarOpen;
    if (!toggled ||
        widget.width == oldWidget.width ||
        MediaQuery.disableAnimationsOf(context)) {
      return;
    }
    final boundary =
        _boundary.currentContext?.findRenderObject() as _RenderSnapshot?;
    final snapshot = boundary?.capture(MediaQuery.devicePixelRatioOf(context));
    if (snapshot == null) return;
    _previous?.image.dispose();
    _previous = snapshot;
    unawaited(
      _progress.forward(from: 0).then((_) {
        if (!mounted) return;
        setState(_discardPrevious);
      }),
    );
  }

  void _discardPrevious() {
    _previous?.image.dispose();
    _previous = null;
  }

  @override
  void dispose() {
    _progress.dispose();
    _discardPrevious();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final child = MediaQuery(
      data: widget.sidebarOpen == null
          ? media
          : media.copyWith(
              size: Size(
                widget.width.clamp(0, ChatWorkspace.columnWidth),
                media.size.height,
              ),
            ),
      child: widget.child,
    );
    final background = context.apolloColors.bg;
    return _SnapshotBoundary(
      key: _boundary,
      child: ClipRect(
        child: ColoredBox(
          color: widget.sidebarOpen == null ? Colors.transparent : background,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final gutter = ChatColumn.gutter(constraints.maxWidth);
              return Stack(
                children: [
                  Positioned(
                    left: gutter - ChatColumn.gutter(widget.width),
                    top: 0,
                    bottom: 0,
                    width: widget.width,
                    child: child,
                  ),
                  if (_previous case final previous?)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: _SnapshotPainter(
                            snapshot: previous,
                            left:
                                gutter - ChatColumn.gutter(previous.size.width),
                            background: background,
                            opacity: _fadeOut,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _SnapshotPainter extends CustomPainter {
  new({
    required this.snapshot,
    required this.left,
    required this.background,
    required this.opacity,
  }) : super(repaint: opacity);

  final _Snapshot snapshot;
  final double left;
  final Color background;
  final Animation<double> opacity;

  // The snapshot is opaque, so fading it over the new layout blends the two
  // without the offscreen layers that a pair of opacity widgets would need.
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = background.withValues(alpha: opacity.value)
      ..filterQuality = FilterQuality.low;
    final bounds =
        Offset(left, size.height - snapshot.size.height) & snapshot.size;
    canvas
      ..save()
      ..clipRect(bounds, clipOp: ui.ClipOp.difference)
      ..drawRect(Offset.zero & size, paint)
      ..restore()
      ..translate(bounds.left, bounds.top)
      ..scale(1 / snapshot.pixelRatio)
      ..drawImage(snapshot.image, Offset.zero, paint);
  }

  @override
  bool shouldRepaint(_SnapshotPainter oldDelegate) =>
      snapshot != oldDelegate.snapshot ||
      left != oldDelegate.left ||
      background != oldDelegate.background ||
      opacity != oldDelegate.opacity;
}

class _SnapshotBoundary extends SingleChildRenderObjectWidget {
  const new({required super.child, super.key});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSnapshot();
}

class _RenderSnapshot extends RenderRepaintBoundary {
  // RenderRepaintBoundary.toImageSync rejects a boundary that is waiting to
  // repaint. The last painted layer is what the reader currently sees.
  _Snapshot? capture(double pixelRatio) {
    final painted = layer;
    if (painted is! OffsetLayer || size.isEmpty) return null;
    return (
      image: painted.toImageSync(Offset.zero & size, pixelRatio: pixelRatio),
      pixelRatio: pixelRatio,
      size: size,
    );
  }
}
