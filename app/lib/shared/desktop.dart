import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

bool get isDesktop =>
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.windows;

TransitionBuilder desktopTitleBar(MethodChannel channel) {
  (Color, Color, Brightness)? previous;
  return (context, child) {
    final theme = Theme.of(context);
    final background = theme.scaffoldBackgroundColor;
    final foreground = theme.colorScheme.onSurface;
    final style = (background, foreground, theme.brightness);
    if (style != previous) {
      previous = style;
      unawaited(
        channel.invokeMethod<void>('setTitleBar', {
          'background': background.toARGB32(),
          'foreground': foreground.toARGB32(),
          'dark': theme.brightness == Brightness.dark,
        }),
      );
    }
    return child!;
  };
}

extension DesktopColors on BuildContext {
  Color get desktopRailColor => Theme.of(this).brightness == Brightness.dark
      ? const Color(0xFF191926)
      : apolloColors.popSunk;
}
