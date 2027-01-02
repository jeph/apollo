import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

const _stopHeight = 40.0;
const _stopShape = BorderRadius.all(Radius.circular(_stopHeight / 2));

/// Says that Pilot is on. It can be dragged out of the way.
class const PilotBanner({
  required final String text,

  /// What the button does, for screen readers.
  required final String stopLabel,
  required final VoidCallback onStop,
  required final VoidCallback onHeld,

  /// How far from where it was held.
  required final ValueChanged<Offset> onDragged,
  required final ValueChanged<Size> onMeasured,
  super.key,
}) extends StatefulWidget {
  @override
  State<PilotBanner> createState() => _PilotBannerState();
}

class _PilotBannerState() extends State<PilotBanner> {
  Offset _start = Offset.zero;

  void _hold(DragStartDetails details) {
    _start = details.localPosition;
    widget.onHeld();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Center(
      child: _Measured(
        onMeasured: widget.onMeasured,
        child: MouseRegion(
          cursor: SystemMouseCursors.move,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: _hold,
            onPanUpdate: (details) =>
                widget.onDragged(details.localPosition - _start),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: colors.raise,
                shape: StadiumBorder(side: BorderSide(color: colors.line)),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 6, 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 14,
                  children: [
                    Flexible(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          widget.text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ApolloTypography.buttonLabel(colors.ink),
                        ),
                      ),
                    ),
                    _buildStop(colors),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStop(ApolloColors colors) => Semantics(
    container: true,
    button: true,
    label: widget.stopLabel,
    onTap: widget.onStop,
    excludeSemantics: true,
    child: Material(
      color: colors.sunk,
      borderRadius: _stopShape,
      child: ApolloInkWell(
        onTap: widget.onStop,
        borderRadius: _stopShape,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _stopHeight),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 16, 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                Icon(Icons.stop_rounded, size: 20, color: colors.ink),
                Text('Stop', style: ApolloTypography.buttonLabel(colors.ink)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class const _Measured({
  required final ValueChanged<Size> onMeasured,
  required super.child,
}) extends SingleChildRenderObjectWidget {
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasured(onMeasured);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasured renderObject) =>
      renderObject._onMeasured = onMeasured;
}

class _RenderMeasured(var ValueChanged<Size> _onMeasured)
    extends RenderProxyBox {
  Size? _told;

  @override
  void performLayout() {
    super.performLayout();
    if (size == _told) return;
    _told = size;
    WidgetsBinding.instance.addPostFrameCallback((_) => _onMeasured(size));
  }
}
