import 'dart:ui';

final _letter = RegExp(r'\p{L}', unicode: true);
final _rightToLeft = RegExp(
  '[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF'
  '\u{10800}-\u{10FFF}\u{1E800}-\u{1EFFF}]',
  unicode: true,
);

/// Follows the first letter.
TextDirection textDirectionOf(String text) {
  final first = _letter.firstMatch(text)?[0];
  return first != null && _rightToLeft.hasMatch(first)
      ? TextDirection.rtl
      : TextDirection.ltr;
}
