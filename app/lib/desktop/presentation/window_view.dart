import 'dart:ui';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Shows [child] in the window of [view], and draws it only when it changed.
///
/// By itself, Flutter draws every window for every frame of any of them:
/// https://github.com/flutter/flutter/issues/164320. Each window has to be one
/// of these, or a moving Pip makes the computer draw all that lies open.
class const WindowView({
  required final FlutterView view,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  @override
  State<WindowView> createState() => _WindowViewState();
}

class _WindowViewState() extends State<WindowView> with WidgetsBindingObserver {
  late final _view = _QuietView(widget.view);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  /// The system waits for a picture after each change, even back to a size that
  /// Flutter has already drawn.
  @override
  void didChangeMetrics() => _view.isChanged = true;

  /// The engine may drop the frame that a hot reload draws at once.
  @override
  void reassemble() {
    super.reassemble();
    WidgetsBinding.instance.addPostFrameCallback((_) => _view.isChanged = true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => View(
    view: _view,
    child: _ChangeProbe(view: _view, child: widget.child),
  );
}

final class _QuietView(final FlutterView _view) implements FlutterView {
  bool isChanged = true;
  bool hasTexture = false;

  /// The only window draws every frame, because Windows asks for one when it
  /// needs a new picture of it.
  bool get _isAlone => RendererBinding.instance.renderViews.length == 1;

  @override
  void render(Scene scene, {Size? size}) {
    if (!isChanged && !hasTexture && !_isAlone) return;
    isChanged = false;
    _view.render(scene, size: size);
  }

  @override
  int get viewId => _view.viewId;
  @override
  PlatformDispatcher get platformDispatcher => _view.platformDispatcher;
  @override
  Display get display => _view.display;
  @override
  double get devicePixelRatio => _view.devicePixelRatio;
  @override
  ViewConstraints get physicalConstraints => _view.physicalConstraints;
  @override
  Size get physicalSize => _view.physicalSize;
  @override
  ViewPadding get viewInsets => _view.viewInsets;
  @override
  ViewPadding get viewPadding => _view.viewPadding;
  @override
  ViewPadding get systemGestureInsets => _view.systemGestureInsets;
  @override
  ViewPadding get padding => _view.padding;
  @override
  GestureSettings get gestureSettings => _view.gestureSettings;
  @override
  List<DisplayFeature> get displayFeatures => _view.displayFeatures;
  @override
  DisplayCornerRadii? get displayCornerRadii => _view.displayCornerRadii;
  @override
  void updateSemantics(SemanticsUpdate update) => _view.updateSemantics(update);
}

class const _ChangeProbe({required final _QuietView view, super.child})
    extends SingleChildRenderObjectWidget {
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderChangeProbe(view);
}

final class _RenderChangeProbe(final _QuietView _view) extends RenderProxyBox {
  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final probe = (layer as _ProbeLayer?) ?? _ProbeLayer(_view);
    layer = probe;
    context.pushLayer(probe, super.paint, offset);
  }
}

/// Flutter adds a layer to the picture again only when something below it
/// changed.
final class _ProbeLayer(final _QuietView _view) extends OffsetLayer {
  @override
  void addToScene(SceneBuilder builder) {
    _view
      ..isChanged = true
      ..hasTexture = _hasTexture(this);
    super.addToScene(builder);
  }

  /// A video changes its picture without a change in any layer.
  static bool _hasTexture(ContainerLayer parent) {
    for (var at = parent.firstChild; at != null; at = at.nextSibling) {
      if (at is TextureLayer) return true;
      if (at is ContainerLayer && _hasTexture(at)) return true;
    }
    return false;
  }
}
