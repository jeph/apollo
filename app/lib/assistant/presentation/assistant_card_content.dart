import 'dart:ui' as ui;

import 'package:apollo/chat/presentation/smooth_height.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Follows the height of its child softly, and fades from one child to the next
/// when the [id] changes.
class AssistantCardContent extends StatefulWidget {
  const new({
    required this.id,
    required this.held,
    required this.child,
    super.key,
  });

  final Object id;

  final HeightHold? held;
  final Widget child;

  @override
  State<AssistantCardContent> createState() => _AssistantCardContentState();
}

class _AssistantCardContentState extends State<AssistantCardContent>
    with SingleTickerProviderStateMixin {
  final GlobalKey _shown = GlobalKey();
  late final _fade = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 120),
  )..addStatusListener(_dropPicture);

  /// The child from before, which itself is gone already.
  ui.Image? _picture;

  @override
  void didUpdateWidget(AssistantCardContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id && !MediaQuery.disableAnimationsOf(context)) {
      _keepPicture();
      _fade.value = 0;
    }
    // Not into a chat that is still empty because its messages are loading.
    if (widget.held != HeightHold.content && _fade.isDismissed) _fade.forward();
  }

  void _keepPicture() {
    final shown = _shown.currentContext?.findRenderObject() as _RenderPictured?;
    _picture?.dispose();
    _picture = shown?.takePicture(MediaQuery.devicePixelRatioOf(context));
  }

  void _dropPicture(AnimationStatus status) {
    if (!status.isCompleted || _picture == null) return;
    setState(() {
      _picture!.dispose();
      _picture = null;
    });
  }

  @override
  void dispose() {
    _picture?.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      _Pictured(
        key: _shown,
        child: SmoothHeight(
          alignment: Alignment.topCenter,
          subject: widget.id,
          held: widget.held,
          child: FadeTransition(
            opacity: _fade,
            child: KeyedSubtree(key: ValueKey(widget.id), child: widget.child),
          ),
        ),
      ),
      if (_picture case final picture?)
        Positioned.fill(
          child: IgnorePointer(
            child: FadeTransition(
              opacity: ReverseAnimation(_fade),
              child: RawImage(
                image: picture,
                scale: MediaQuery.devicePixelRatioOf(context),
                fit: BoxFit.none,
                alignment: Alignment.topCenter,
              ),
            ),
          ),
        ),
    ],
  );
}

class _Pictured extends SingleChildRenderObjectWidget {
  const new({required super.child, super.key});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderPictured();
}

class _RenderPictured extends RenderProxyBox {
  @override
  bool get isRepaintBoundary => true;

  /// Null when there is nothing to see.
  ui.Image? takePicture(double pixelRatio) => size.isEmpty
      ? null
      : (layer as OffsetLayer?)?.toImageSync(
          Offset.zero & size,
          pixelRatio: pixelRatio,
        );
}
