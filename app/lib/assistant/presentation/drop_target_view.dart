import 'package:apollo/assistant/data/drop_target.dart';
import 'package:apollo/shared/native/floating_dock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

const _radius = 32.0;
const _growth = 4.0;
const _color = Color(0xdd1e1e2e);
const _hitColor = Color(0xfff38ba8);
const _hintColor = Color(0xee1e1e2e);
const _white = Color(0xffffffff);

/// The X that slides in from below while Pip is dragged, as Android draws it.
class const DropTargetView({
  required final ValueListenable<DropTargetLook> look,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: look,
    builder: (_, look, _) => Transform.translate(
      offset: Offset(0, _hiddenBy * (1 - look.reveal)),
      child: Stack(
        alignment: .topCenter,
        children: [
          const Positioned.fill(child: SizedBox()),
          Positioned(
            top: DropTarget.above - _radius - _growth,
            child: CustomPaint(
              size: const Size.square(2 * (_radius + _growth)),
              painter: _CrossPainter(isCaptured: look.isCaptured),
            ),
          ),
          Positioned(
            top: DropTarget.above + 55,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                color: _hintColor,
                borderRadius: .all(.circular(15)),
              ),
              child: Padding(
                padding: const .symmetric(horizontal: 12, vertical: 6),
                child: Text(
                  dropHint(hangsUp: look.hangsUp, isCaptured: look.isCaptured),
                  textDirection: .ltr,
                  style: const TextStyle(
                    color: _white,
                    fontSize: 13,
                    fontWeight: .bold,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

const double _hiddenBy = DropTarget.below + _radius + 5;

class const _CrossPainter({required final bool _isCaptured})
    extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(.zero);
    final radius = _isCaptured ? _radius + _growth : _radius;
    final stroke = Paint()
      ..color = _white
      ..style = .stroke
      ..strokeWidth = 2;
    canvas
      ..drawCircle(
        center,
        radius,
        Paint()..color = _isCaptured ? _hitColor : _color,
      )
      ..drawCircle(center, radius - 1, stroke);
    stroke.strokeWidth = 3;
    const arm = Offset(10, 10);
    const other = Offset(10, -10);
    canvas
      ..drawLine(center - arm, center + arm, stroke)
      ..drawLine(center - other, center + other, stroke);
  }

  @override
  bool shouldRepaint(_CrossPainter old) => _isCaptured != old._isCaptured;
}
