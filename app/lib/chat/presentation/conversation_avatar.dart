import 'package:material_ui/material_ui.dart';

const _conversationPalette = [
  Color(0xFFBCD9FF),
  Color(0xFFFFD4B5),
  Color(0xFFB7EAD8),
  Color(0xFFDECAFF),
  Color(0xFFFFE6A8),
  Color(0xFFB5E6F3),
  Color(0xFFFFC7D6),
  Color(0xFFD1EBB6),
  Color(0xFFC8CCFF),
  Color(0xFFF4C9ED),
];

Color conversationColorFor(String id) {
  var hash = 0;
  for (var i = 0; i < id.length; i++) {
    hash = (hash * 31 + id.codeUnitAt(i)) & 0x7fffffff;
  }
  return _conversationPalette[hash % _conversationPalette.length];
}

String conversationEmojiFor(String? emoji) {
  final glyph = emoji?.trim();
  return glyph == null || glyph.isEmpty ? '💬' : glyph;
}
