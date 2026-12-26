import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

class const SnapshotBoundary({required super.child, super.key})
    extends SingleChildRenderObjectWidget {
  @override
  RenderObject createRenderObject(BuildContext context) => RenderSnapshot();
}

class RenderSnapshot() extends RenderProxyBox {
  @override
  bool get isRepaintBoundary => true;

  /// What was painted last, or null when there is nothing to see.
  // RenderRepaintBoundary.toImageSync rejects a boundary that is waiting to
  // repaint.
  ui.Image? capture(double pixelRatio) => size.isEmpty
      ? null
      : (layer as OffsetLayer?)?.toImageSync(
          Offset.zero & size,
          pixelRatio: pixelRatio,
        );
}
