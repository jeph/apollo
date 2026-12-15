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

enum _Glyph { compose, menu, collapse }

class ChatHeaderIcon extends StatelessWidget {
  const new compose({super.key}) : _glyph = _Glyph.compose;
  const new menu({super.key}) : _glyph = _Glyph.menu;
  const new collapse({super.key}) : _glyph = _Glyph.collapse;

  final _Glyph _glyph;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    return CustomPaint(
      size: Size.square(theme.size!),
      painter: _HeaderIconPainter(theme.color!, _glyph),
    );
  }
}

class _HeaderIconPainter extends CustomPainter {
  const new(this.color, this.glyph);

  final Color color;
  final _Glyph glyph;

  static final _sidebar = Path()
    ..addRRect(RRect.fromLTRBR(3, 4, 21, 20, const Radius.circular(3)))
    ..moveTo(9, 4)
    ..lineTo(9, 20);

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
    final path = switch (glyph) {
      _Glyph.compose => _pencil,
      _Glyph.menu => _menu,
      _Glyph.collapse => _sidebar,
    };
    canvas
      ..save()
      ..scale(size.width / 24)
      ..drawPath(path, pen)
      ..restore();
  }

  @override
  bool shouldRepaint(_HeaderIconPainter oldDelegate) =>
      color != oldDelegate.color || glyph != oldDelegate.glyph;
}
