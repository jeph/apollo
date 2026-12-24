import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/presentation/conversation_preview.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const hebrew = 'שלום איך מגיעים לטירה העתיקה ומה שעות הפתיחה שלה';
  for (final (name, text) in [
    ('Hebrew', hebrew),
    ('Arabic', '«كيف أصل إلى القلعة القديمة وما هي ساعات العمل فيها»'),
    ('marked-up Hebrew', '**$hebrew**'),
  ]) {
    testWidgets('should cut long $name at its end', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.light(),
          home: Center(
            child: SizedBox(
              width: 200,
              child: ConversationPreview(
                text: text,
                style: const TextStyle(fontSize: 14),
              ),
            ),
          ),
        ),
      );
      final line = tester.renderObject<RenderParagraph>(find.byType(RichText));
      expect(line.didExceedMaxLines, isTrue);
      final start = line.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: 1),
      );
      expect(start.single.right, closeTo(200, 13));
    });
  }

  testWidgets('should keep a short right-to-left text on the left', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ApolloTheme.light(),
        home: const Center(
          child: SizedBox(
            width: 200,
            child: ConversationPreview(
              text: 'שלום',
              style: TextStyle(fontSize: 14),
            ),
          ),
        ),
      ),
    );
    final line = tester.renderObject<RenderParagraph>(find.byType(RichText));
    final all = line.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: 4),
    );
    expect(all.first.left, closeTo(0, 1));
  });
}
