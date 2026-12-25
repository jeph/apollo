import 'package:material_ui/material_ui.dart';

class ApolloLogo extends StatelessWidget {
  const new({required this.size, this.brightness, super.key});

  final double size;
  final Brightness? brightness;

  @override
  Widget build(BuildContext context) {
    final background = brightness ?? Theme.of(context).brightness;
    return Image.asset(
      background == Brightness.dark
          ? 'assets/branding/apollo_dark.png'
          : 'assets/branding/apollo_light.png',
      width: size,
      height: size,
      excludeFromSemantics: true,
    );
  }
}
