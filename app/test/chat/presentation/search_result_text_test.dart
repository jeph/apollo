import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/chat/presentation/search_result_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('plainSnippet', () {
    test('should drop Markdown syntax around matches', () {
      expect(
        plainSnippet(const [
          SnippetPart('## Lease\n\n- Give **60 days** '),
          SnippetPart('notice', isMatch: true),
          SnippetPart(' to `A. Reyes`\n- See [the lease](https://x.test/a)'),
        ]),
        const [
          SnippetPart('Lease Give 60 days '),
          SnippetPart('notice', isMatch: true),
          SnippetPart(' to A. Reyes See the lease'),
        ],
      );
    });

    test('should drop table rules and pieces that become empty', () {
      expect(
        plainSnippet(const [
          SnippetPart('**'),
          SnippetPart('Rent', isMatch: true),
          SnippetPart('**\n| --- | :---: |\n1,900'),
        ]),
        const [SnippetPart('Rent', isMatch: true), SnippetPart(' 1,900')],
      );
    });

    test('should keep dashes, underscores and arithmetic inside a line', () {
      const parts = [
        SnippetPart('snake_case', isMatch: true),
        SnippetPart(' - 3 * 4 > 2'),
      ];

      expect(plainSnippet(parts), parts);
    });
  });
}
