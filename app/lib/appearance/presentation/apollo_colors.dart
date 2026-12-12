import 'package:material_ui/material_ui.dart';

@immutable
final class ApolloColors extends ThemeExtension<ApolloColors> {
  const new({
    required this.paletteName,
    required this.bg,
    required this.raise,
    required this.sunk,
    required this.popSunk,
    required this.halo,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.line,
    required this.line2,
    required this.accent,
    required this.accentInk,
    required this.wash,
    required this.alert,
    required this.bubble,
    required this.bubbleInk,
    required this.scrim,
  });

  static const voicePlay = Color(0xFF5865F2);
  static const Color voicePlayInk = Colors.white;

  static const mocha = ApolloColors(
    paletteName: 'Catppuccin Mocha',
    bg: Color(0xFF1E1E2E),
    raise: Color(0xFF27273A),
    sunk: Color(0xFF2B2C3F),
    popSunk: Color(0xFF343549),
    halo: Color(0xFF26273A),
    ink: Color(0xFFCDD6F4),
    ink2: Color(0xFFA6ADC8),
    ink3: Color(0xFF6C7086),
    line: Color(0x17CDD6F4),
    line2: Color(0x2ECDD6F4),
    accent: Color(0xFFCBA6F7),
    accentInk: Color(0xFF11111B),
    wash: Color(0xFF3A344E),
    alert: Color(0xFFF38BA8),
    bubble: Color(0xFF45475A),
    bubbleInk: Color(0xFFCDD6F4),
    scrim: Color(0xA811111B),
  );

  static const latte = ApolloColors(
    paletteName: 'Catppuccin Latte',
    bg: Color(0xFFEFF1F5),
    raise: Color(0xFFF7F8FB),
    sunk: Color(0xFFDCE0E8),
    popSunk: Color(0xFFE6E9EF),
    halo: Color(0xFFE6E9EF),
    ink: Color(0xFF4C4F69),
    ink2: Color(0xFF6C6F85),
    ink3: Color(0xFF9CA0B0),
    line: Color(0x174C4F69),
    line2: Color(0x2E4C4F69),
    accent: Color(0xFF8839EF),
    accentInk: Color(0xFFFFFFFF),
    wash: Color(0xFFDFD4F4),
    alert: Color(0xFFD20F39),
    bubble: Color(0xFF4C4F69),
    bubbleInk: Color(0xFFEFF1F5),
    scrim: Color(0x6B4C4F69),
  );

  final String paletteName;
  final Color bg;
  final Color raise;
  final Color sunk;
  final Color popSunk;
  final Color halo;
  final Color ink;
  final Color ink2;
  final Color ink3;
  final Color line;
  final Color line2;
  final Color accent;
  final Color accentInk;
  final Color wash;
  final Color alert;
  final Color bubble;
  final Color bubbleInk;
  final Color scrim;

  @override
  ApolloColors copyWith({
    String? paletteName,
    Color? bg,
    Color? raise,
    Color? sunk,
    Color? popSunk,
    Color? halo,
    Color? ink,
    Color? ink2,
    Color? ink3,
    Color? line,
    Color? line2,
    Color? accent,
    Color? accentInk,
    Color? wash,
    Color? alert,
    Color? bubble,
    Color? bubbleInk,
    Color? scrim,
  }) {
    return ApolloColors(
      paletteName: paletteName ?? this.paletteName,
      bg: bg ?? this.bg,
      raise: raise ?? this.raise,
      sunk: sunk ?? this.sunk,
      popSunk: popSunk ?? this.popSunk,
      halo: halo ?? this.halo,
      ink: ink ?? this.ink,
      ink2: ink2 ?? this.ink2,
      ink3: ink3 ?? this.ink3,
      line: line ?? this.line,
      line2: line2 ?? this.line2,
      accent: accent ?? this.accent,
      accentInk: accentInk ?? this.accentInk,
      wash: wash ?? this.wash,
      alert: alert ?? this.alert,
      bubble: bubble ?? this.bubble,
      bubbleInk: bubbleInk ?? this.bubbleInk,
      scrim: scrim ?? this.scrim,
    );
  }

  @override
  ApolloColors lerp(covariant ThemeExtension<ApolloColors>? other, double t) {
    if (other is! ApolloColors) {
      return this;
    }
    return ApolloColors(
      paletteName: t < 0.5 ? paletteName : other.paletteName,
      bg: Color.lerp(bg, other.bg, t)!,
      raise: Color.lerp(raise, other.raise, t)!,
      sunk: Color.lerp(sunk, other.sunk, t)!,
      popSunk: Color.lerp(popSunk, other.popSunk, t)!,
      halo: Color.lerp(halo, other.halo, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      ink2: Color.lerp(ink2, other.ink2, t)!,
      ink3: Color.lerp(ink3, other.ink3, t)!,
      line: Color.lerp(line, other.line, t)!,
      line2: Color.lerp(line2, other.line2, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentInk: Color.lerp(accentInk, other.accentInk, t)!,
      wash: Color.lerp(wash, other.wash, t)!,
      alert: Color.lerp(alert, other.alert, t)!,
      bubble: Color.lerp(bubble, other.bubble, t)!,
      bubbleInk: Color.lerp(bubbleInk, other.bubbleInk, t)!,
      scrim: Color.lerp(scrim, other.scrim, t)!,
    );
  }
}

extension ApolloColorsContext on BuildContext {
  ApolloColors get apolloColors {
    final extension = Theme.of(this).extension<ApolloColors>();
    if (extension != null) {
      return extension;
    }
    return Theme.of(this).brightness == Brightness.dark
        ? ApolloColors.mocha
        : ApolloColors.latte;
  }
}
