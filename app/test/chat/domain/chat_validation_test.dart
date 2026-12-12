import 'dart:convert';

import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Chat validation', () {
    test('should accept valid conversation and client message identifiers '
        'including 128-character boundary', () {
      final maxLenId = 'a' * maxChatIdentifierLength;

      expect(validateConversationId('conv-1_alpha.2'), 'conv-1_alpha.2');
      expect(validateConversationId(maxLenId), maxLenId);
      expect(validateClientMessageId('inbox'), 'inbox');
      expect(validateClientMessageId(maxLenId), maxLenId);
    });

    test('should reject reserved inbox, malformed, empty, or over-length '
        'conversation IDs', () {
      final invalidIds = [
        '',
        'inbox',
        'INBOX',
        'conv:colon',
        'conv/slash',
        'conv..dots',
        '-leading-dash',
        'has space',
        'a' * (maxChatIdentifierLength + 1),
      ];

      for (final invalid in invalidIds) {
        expect(
          () => validateConversationId(invalid),
          throwsArgumentError,
          reason: 'Expected "$invalid" to be rejected',
        );
      }
    });

    test('should preserve exact whitespace in non-blank outgoing text and '
        'reject blank or oversized UTF-8 payloads', () {
      const formatted = '  line 1\n```dart\n  print("🚀");\n```\n';
      expect(validateOutgoingMessageText(formatted), equals(formatted));

      expect(
        () => validateOutgoingMessageText('   \n\t  '),
        throwsArgumentError,
      );

      final exactLimit = 'a' * maxOutgoingMessageTextBytes;
      expect(validateOutgoingMessageText(exactLimit), equals(exactLimit));

      final overLimitMultiByte = '€' * ((maxOutgoingMessageTextBytes ~/ 3) + 1);
      expect(
        utf8.encode(overLimitMultiByte).length,
        greaterThan(maxOutgoingMessageTextBytes),
      );
      expect(
        () => validateOutgoingMessageText(overLimitMultiByte),
        throwsArgumentError,
      );
    });

    test('should derive compact single-line previews and truncate cleanly on '
        'Unicode boundaries', () {
      expect(deriveMessagePreview('  hello \n\n  world\t!  '), 'hello world !');
      expect(deriveMessagePreview('   \n  '), '');

      final longEmoji = '🚀' * (maxConversationPreviewCharacters + 20);
      final preview = deriveMessagePreview(longEmoji);
      expect(preview.runes.length, equals(maxConversationPreviewCharacters));
      expect(preview.endsWith('…'), isTrue);
    });

    test('should validate and normalize conversation titles across whitespace, '
        'invisible characters, control characters, and Unicode boundaries', () {
      expect(
        validateConversationTitle('  Lisbon\u200B  in\n\tMarch 🇵🇹  '),
        equals('Lisbon in March 🇵🇹'),
      );

      final exactEmoji = '🚀' * maxConversationTitleLength;
      expect(validateConversationTitle(exactEmoji), equals(exactEmoji));

      final overLimitEmoji = '🚀' * (maxConversationTitleLength + 1);
      expect(
        conversationTitleValidationError(overLimitEmoji),
        equals('Title must be at most $maxConversationTitleLength characters'),
      );
      expect(
        () => validateConversationTitle(overLimitEmoji),
        throwsArgumentError,
      );

      expect(
        conversationTitleValidationError('   \u200B\uFEFF\n\t  '),
        equals('Title must not be empty'),
      );
      expect(
        conversationTitleValidationError('Bad\x00Title'),
        equals('Title must not contain control characters'),
      );
      expect(
        conversationTitleValidationError('Bad\x7FTitle'),
        equals('Title must not contain control characters'),
      );
    });
  });
}
