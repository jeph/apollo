import 'package:apollo/appearance/presentation/ambient_animation.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:material_ui/material_ui.dart';

/// The frame for a floating window that only the mouse and screen readers use.
///
/// All windows share one focus. A page of a [Navigator] would take it from the
/// text field the user types in, and the next Return would press a button here.
class const KeylessWindow({
  required final AppearanceController appearance,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: appearance,
    builder: (_, _) => AmbientScope(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ApolloTheme.light(),
        darkTheme: ApolloTheme.dark(),
        themeMode: toFlutterThemeMode(appearance.mode),
        // Without a Navigator, nothing else holds the names of its buttons.
        builder: (_, _) => Overlay.wrap(
          child: ExcludeFocus(
            child: Material(type: MaterialType.transparency, child: child),
          ),
        ),
      ),
    ),
  );
}
