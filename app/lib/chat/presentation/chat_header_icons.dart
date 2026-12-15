import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:material_ui/material_ui.dart';

class NewConversationButton extends StatelessWidget {
  const new({required this.onPressed, super.key});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => ApolloRoundIconButton(
    tooltip: 'New conversation',
    onPressed: onPressed,
    icon: const ChatHeaderIcon.compose(),
  );
}

class ChatHeaderIcon extends StatelessWidget {
  const new compose({super.key}) : _compose = true;
  const new menu({super.key}) : _compose = false;

  final bool _compose;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    return CustomPaint(
      size: Size.square(theme.size!),
      painter: _HeaderIconPainter(theme.color!, compose: _compose),
    );
  }
}

class _HeaderIconPainter extends CustomPainter {
  const new(this.color, {required this.compose});

  final Color color;
  final bool compose;

  static final _menu = Path()
    ..moveTo(5, 9)
    ..lineTo(19, 9)
    ..moveTo(5, 15)
    ..lineTo(14, 15);

  static final _pencil = Path()
    ..moveTo(12, 5)
    ..lineTo(6, 5)
    ..quadraticBezierTo(3, 5, 3, 8)
    ..lineTo(3, 18)
    ..quadraticBezierTo(3, 21, 6, 21)
    ..lineTo(16, 21)
    ..quadraticBezierTo(19, 21, 19, 18)
    ..lineTo(19, 12)
    ..moveTo(17, 4)
    ..arcToPoint(const Offset(20.3, 7.3), radius: const Radius.circular(2.3))
    ..lineTo(11.9, 15.7)
    ..lineTo(7.9, 16.4)
    ..lineTo(8.7, 12.4)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas
      ..save()
      ..scale(size.width / 24)
      ..drawPath(compose ? _pencil : _menu, pen)
      ..restore();
  }

  @override
  bool shouldRepaint(_HeaderIconPainter oldDelegate) =>
      color != oldDelegate.color || compose != oldDelegate.compose;
}
