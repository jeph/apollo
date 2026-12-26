import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:material_ui/material_ui.dart';

const apolloSansFontFamily = 'Plus Jakarta Sans';
const apolloMonoFontFamily = 'Geist Mono';

abstract final class ApolloTypography() {
  static TextStyle _sans(
    double size,
    double lineHeight,
    FontWeight weight,
    Color color, {
    double? letterSpacingEm,
  }) => TextStyle(
    fontFamily: apolloSansFontFamily,
    fontSize: size,
    height: lineHeight / size,
    fontWeight: weight,
    letterSpacing: letterSpacingEm == null ? null : letterSpacingEm * size,
    color: color,
  );

  static TextStyle wordmark(ApolloColors colors) =>
      _sans(86, 88, FontWeight.w700, colors.ink, letterSpacingEm: -0.055);

  static TextStyle greeting(ApolloColors colors) =>
      _sans(46, 50, FontWeight.w700, colors.ink, letterSpacingEm: -0.045);

  static TextStyle heading(ApolloColors colors) =>
      _sans(32, 38, FontWeight.w700, colors.ink, letterSpacingEm: -0.04);

  static TextStyle title(ApolloColors colors) =>
      _sans(20, 28, FontWeight.w600, colors.ink, letterSpacingEm: -0.02);

  static TextStyle barTitle(ApolloColors colors) =>
      _sans(16, 20, FontWeight.w600, colors.ink);

  static TextStyle barSubtitle(ApolloColors colors) =>
      _sans(12, 15, FontWeight.w400, colors.ink3);

  static TextStyle body(ApolloColors colors) =>
      _sans(16, 24, FontWeight.w400, colors.ink);

  static TextStyle message(ApolloColors colors) =>
      body(colors).copyWith(fontSize: 14, height: 21 / 14);

  static TextStyle lede(ApolloColors colors) =>
      _sans(20, 28, FontWeight.w400, colors.ink2);

  static TextStyle subtitle(ApolloColors colors) =>
      _sans(17, 25, FontWeight.w400, colors.ink2);

  static TextStyle sectionLabel(ApolloColors colors) =>
      _sans(13.5, 18, FontWeight.w600, colors.ink3);

  static TextStyle caption(ApolloColors colors) =>
      _sans(12.5, 16, FontWeight.w500, colors.ink3);

  static TextStyle mono(ApolloColors colors) => TextStyle(
    fontFamily: apolloMonoFontFamily,
    fontSize: 13,
    height: 18 / 13,
    fontWeight: FontWeight.w400,
    color: colors.ink2,
  );

  static TextStyle inlineCode(ApolloColors colors) => TextStyle(
    fontFamily: apolloMonoFontFamily,
    fontSize: 12.5,
    height: 18 / 12.5,
    fontWeight: FontWeight.w500,
    color: colors.ink,
  );

  static TextStyle rowValue(ApolloColors colors) =>
      _sans(15, 22, FontWeight.w400, colors.ink2);

  static TextStyle buttonLabel(Color color) => TextStyle(
    fontFamily: apolloSansFontFamily,
    fontSize: 17,
    fontWeight: FontWeight.w600,
    color: color,
  );

  static TextStyle quietButtonLabel(Color color) => TextStyle(
    fontFamily: apolloSansFontFamily,
    fontSize: 16,
    fontWeight: FontWeight.w500,
    color: color,
  );

  static TextStyle segmentLabel(Color color) => TextStyle(
    fontFamily: apolloSansFontFamily,
    fontSize: 14.5,
    fontWeight: FontWeight.w500,
    color: color,
  );

  static TextTheme buildTextTheme(ApolloColors colors) {
    return TextTheme(
      displayLarge: wordmark(colors),
      displayMedium: greeting(colors),
      headlineLarge: heading(colors),
      headlineSmall: title(colors),
      titleMedium: barTitle(colors),
      titleSmall: sectionLabel(colors),
      bodyLarge: body(colors),
      bodyMedium: rowValue(colors).copyWith(color: colors.ink),
      bodySmall: caption(colors),
      labelLarge: buttonLabel(colors.ink),
      labelMedium: segmentLabel(colors.ink2),
      labelSmall: caption(colors),
    );
  }
}
