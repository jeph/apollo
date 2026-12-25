import 'package:material_ui/material_ui.dart';

@immutable
final class const ApolloColors({
  required final Color bg,
  required final Color raise,
  required final Color sunk,
  required final Color popSunk,
  required final Color halo,
  required final Color ink,
  required final Color ink2,
  required final Color ink3,
  required final Color line,
  required final Color line2,
  required final Color accent,
  required final Color accentInk,
  required final Color wash,
  required final Color alert,
  required final Color bubble,
  required final Color bubbleInk,
  required final Color scrim,
}) extends ThemeExtension<ApolloColors> {
  static const voicePlay = Color(0xFF5865F2);
  static const Color voicePlayInk = Colors.white;

  static const mocha = ApolloColors(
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

  @override
  ApolloColors copyWith() => this;

  @override
  ApolloColors lerp(covariant ApolloColors other, double t) {
    return ApolloColors(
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
  ApolloColors get apolloColors => Theme.of(this).extension<ApolloColors>()!;
}
