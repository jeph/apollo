import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:material_ui/material_ui.dart';

const apolloSansFontFamily = 'Plus Jakarta Sans';
const apolloMonoFontFamily = 'Geist Mono';

abstract final class ApolloTypography() {
  static TextStyle wordmark(ApolloColors colors) => TextStyle(
    fontFamily: apolloSansFontFamily,
    fontSize: 86,
    height: 88 / 86,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.055 * 86,
    color: colors.ink,
  );

  static TextStyle greeting(ApolloColors colors) => TextStyle(
    fontFamily: apolloSansFontFamily,
    fontSize: 46,
    height: 50 / 46,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.045 * 46,
    color: colors.ink,
  );

  static TextStyle heading(ApolloColors colors) => TextStyle(
    fontFamily: apolloSansFontFamily,
    fontSize: 32,
    height: 38 / 32,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.04 * 32,
    color: colors.ink,
  );

  static TextStyle title(ApolloColors colors) => TextStyle(
    fontFamily: apolloSansFontFamily,
    fontSize: 20,
    height: 28 / 20,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.02 * 20,
    color: colors.ink,
  );

  static TextStyle barTitle(ApolloColors colors) => TextStyle(
    fontFamily: apolloSansFontFamily,
    fontSize: 16,
    height: 20 / 16,
    fontWeight: FontWeight.w600,
    color: colors.ink,
  );

  static TextStyle barSubtitle(ApolloColors colors) => TextStyle(
    fontFamily: apolloSansFontFamily,
    fontSize: 12,
    height: 15 / 12,
    fontWeight: FontWeight.w400,
    color: colors.ink3,
  );

  static TextStyle body(ApolloColors colors) => TextStyle(
    fontFamily: apolloSansFontFamily,
    fontSize: 16,
    height: 24 / 16,
    fontWeight: FontWeight.w400,
    color: colors.ink,
  );

  static TextStyle message(ApolloColors colors) =>
      body(colors).copyWith(fontSize: 14, height: 21 / 14);

  static TextStyle lede(ApolloColors colors) => TextStyle(
    fontFamily: apolloSansFontFamily,
    fontSize: 20,
    height: 28 / 20,
    fontWeight: FontWeight.w400,
    color: colors.ink2,
  );

  static TextStyle subtitle(ApolloColors colors) => TextStyle(
    fontFamily: apolloSansFontFamily,
    fontSize: 17,
    height: 25 / 17,
    fontWeight: FontWeight.w400,
    color: colors.ink2,
  );

  static TextStyle sectionLabel(ApolloColors colors) => TextStyle(
    fontFamily: apolloSansFontFamily,
    fontSize: 13.5,
    height: 18 / 13.5,
    fontWeight: FontWeight.w600,
    color: colors.ink3,
  );

  static TextStyle caption(ApolloColors colors) => TextStyle(
    fontFamily: apolloSansFontFamily,
    fontSize: 12.5,
    height: 16 / 12.5,
    fontWeight: FontWeight.w500,
    color: colors.ink3,
  );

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

  static TextStyle rowValue(ApolloColors colors) => TextStyle(
    fontFamily: apolloSansFontFamily,
    fontSize: 15,
    height: 22 / 15,
    fontWeight: FontWeight.w400,
    color: colors.ink2,
  );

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
