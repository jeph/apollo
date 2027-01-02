import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/shared/tooltip_name.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

ThemeMode toFlutterThemeMode(AppearanceMode mode) {
  return switch (mode) {
    AppearanceMode.auto => ThemeMode.system,
    AppearanceMode.light => ThemeMode.light,
    AppearanceMode.dark => ThemeMode.dark,
  };
}

abstract final class ApolloTheme() {
  static ThemeData dark() => _build(ApolloColors.mocha, Brightness.dark);

  static ThemeData light() => _build(ApolloColors.latte, Brightness.light);

  static Widget _nameIconButton(
    BuildContext context,
    Set<WidgetState> _,
    Widget? icon,
  ) => TooltipName(
    tooltip: context.findAncestorWidgetOfExactType<IconButton>()?.tooltip,
    child: icon!,
  );

  static ThemeData _build(ApolloColors colors, Brightness brightness) {
    final textTheme = ApolloTypography.buildTextTheme(colors);
    const clickable = ButtonStyle(
      mouseCursor: WidgetStateMouseCursor.clickable,
    );
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: colors.accent,
      onPrimary: colors.accentInk,
      primaryContainer: colors.wash,
      onPrimaryContainer: colors.ink,
      secondary: colors.bubble,
      onSecondary: colors.bubbleInk,
      secondaryContainer: colors.sunk,
      onSecondaryContainer: colors.ink,
      error: colors.alert,
      onError: colors.accentInk,
      surface: colors.bg,
      onSurface: colors.ink,
      surfaceContainerLowest: colors.bg,
      surfaceContainerLow: colors.raise,
      surfaceContainer: colors.sunk,
      surfaceContainerHigh: colors.popSunk,
      surfaceContainerHighest: colors.bubble,
      onSurfaceVariant: colors.ink2,
      outline: colors.line2,
      outlineVariant: colors.line,
      scrim: colors.scrim,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: apolloSansFontFamily,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colors.bg,
      canvasColor: colors.bg,
      dividerColor: colors.line,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      hoverColor: colors.line,
      iconButtonTheme: IconButtonThemeData(
        style: defaultTargetPlatform == TargetPlatform.macOS
            ? clickable.copyWith(foregroundBuilder: _nameIconButton)
            : clickable,
      ),
      filledButtonTheme: const FilledButtonThemeData(style: clickable),
      textButtonTheme: const TextButtonThemeData(style: clickable),
      menuButtonTheme: const MenuButtonThemeData(style: clickable),
      radioTheme: const RadioThemeData(
        mouseCursor: WidgetStateMouseCursor.clickable,
      ),
      textTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[colors],
      appBarTheme: AppBarTheme(
        backgroundColor: colors.bg,
        foregroundColor: colors.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: ApolloTypography.barTitle(colors),
      ),
      cardTheme: CardThemeData(
        color: colors.sunk,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: const RoundedRectangleBorder(
          borderRadius: ApolloRadii.cardBorder,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.raise,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: ApolloRadii.dialogBorder,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.sunk,
        hintStyle: ApolloTypography.body(colors).copyWith(color: colors.ink3),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 14,
        ),
        border: const OutlineInputBorder(
          borderRadius: ApolloRadii.cardBorder,
          borderSide: BorderSide.none,
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: ApolloRadii.cardBorder,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: ApolloRadii.cardBorder,
          borderSide: BorderSide(color: colors.accent, width: 1.5),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colors.line,
        thickness: 1,
        space: 1,
      ),
    );
  }
}
