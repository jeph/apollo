import 'dart:convert';

import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Attachment selection', () {
    test(
      'should keep file order and recognize an image without a suffix',
      () async {
        final text = utf8.encode('Agenda');
        final image = base64Decode('iVBORw0KGgo=');
        final result = await readAttachments(
          [
            (
              name: 'café notes.txt',
              length: () async => text.length,
              readAsBytes: () async => text,
            ),
            (
              name: 'image',
              length: () async => null,
              readAsBytes: () async => image,
            ),
          ],
          const [],
          source: AttachmentSource.files,
        );
        expect(result, [
          OutgoingAttachment(
            name: 'café notes.txt',
            mimeType: 'text/plain',
            bytes: text,
          ),
          OutgoingAttachment(
            name: 'image',
            mimeType: 'image/png',
            bytes: image,
          ),
        ]);
      },
    );

    for (final source in [AttachmentSource.photos, AttachmentSource.camera]) {
      test('should preview a JPEG from ${source.name} inline', () async {
        final bytes = base64Decode('/9j/4AAQSkZJRgAB');
        final result = await readAttachments(
          [
            (
              name: '149760.jpg',
              length: () async => bytes.length,
              readAsBytes: () async => bytes,
            ),
          ],
          const [],
          source: source,
        );

        expect(result, [
          OutgoingAttachment(
            name: '149760.jpg',
            mimeType: 'image/jpeg',
            bytes: bytes,
            inlineImage: true,
          ),
        ]);
      });
    }

    test(
      'should include the draft in the size limit before reading bytes',
      () async {
        final existing = OutgoingAttachment(
          name: 'notes.txt',
          mimeType: 'text/plain',
          bytes: utf8.encode('x'),
        );
        await expectLater(
          readAttachments(
            [
              (
                name: 'archive.zip',
                length: () async => maxAttachmentBytes,
                readAsBytes: () async =>
                    fail('File exceeds remaining capacity'),
              ),
            ],
            [existing],
            source: AttachmentSource.files,
          ),
          throwsA(const AttachmentSelectionException(attachmentsTooLarge)),
        );
      },
    );
  });

  group('Chat validation', () {
    test('should label only standalone voice recordings as voice messages', () {
      const memo = ChatAttachment(
        id: 'aabbccddeeff00112233445566778899',
        name: 'voice-123.m4a',
        mimeType: 'audio/mp4',
        sizeBytes: 8192,
      );
      const file = ChatAttachment(
        id: '00112233445566778899aabbccddeeff',
        name: 'voice-567.m4a',
        mimeType: 'application/octet-stream',
        sizeBytes: 200,
      );
      expect(messagePreviewSource('', [memo]), 'Voice message');
      expect(messagePreviewSource('Notes', [memo]), 'Notes');
      expect(messagePreviewSource('', [memo, file]), memo.name);
      expect(messagePreviewSource('', [file]), file.name);
    });

    test('should preview what the voice said since the last request', () {
      const asked = (isUser: true, isRequest: true, text: 'Which platform?');
      const answered = (isUser: false, isRequest: false, text: 'Platform 4.');
      const thanked = (isUser: true, isRequest: false, text: 'Obrigado 🚆');

      expect(
        [
          for (final lines in [
            [asked],
            [asked, answered],
            [asked, answered, thanked],
            [answered, asked],
            [thanked],
          ])
            messagePreviewSource('At 9', const [], spokenLines: lines),
        ],
        ['At 9', 'Platform 4.', 'Platform 4.', 'At 9', 'At 9'],
      );
      expect(
        messagePreviewSource('', const [], spokenLines: const [thanked]),
        'Obrigado 🚆',
      );
    });

    test('should say that Hermes was stopped when only activity is left', () {
      expect(messagePreviewSource('', const []), 'Stopped');
    });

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
