import 'package:material_ui/material_ui.dart';

class const ApolloLogo({
  required final double size,
  final Brightness? brightness,
  super.key,
}) extends StatelessWidget {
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
