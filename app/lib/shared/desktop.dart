import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

bool get isDesktop =>
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.windows;

extension DesktopColors on BuildContext {
  Color get desktopRailColor => Theme.of(this).brightness == Brightness.dark
      ? const Color(0xFF191926)
      : apolloColors.popSunk;
}
