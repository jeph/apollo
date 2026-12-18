import 'dart:typed_data';

import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/shared_content.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/chat_fakes.dart';

void main() {
  group('Shared content routing', () {
    test('should treat shared commands as ordinary text', () async {
      final stack = await TestChatStack.open();
      addTearDown(stack.dispose);
      stack.controller.routeSharedContent(SharedContent(text: '/new'));
      expect(stack.controller.page.share?.message(''), 'Shared text\n/new');
    });

    test('should preserve a full draft when another file arrives', () async {
      final stack = await TestChatStack.open();
      addTearDown(stack.dispose);
      final file = OutgoingAttachment(
        name: 'note.pdf',
        mimeType: 'application/pdf',
        bytes: Uint8List.fromList([1, 2, 3]),
      );
      final chat = stack.controller..openConversation('trip');
      chat.page.draftAttachments = List.filled(maxAttachmentCount, file);
      chat.routeSharedContent(
        SharedContent(attachments: [file], useCurrent: true),
      );
      expect(chat.activeConversationId, isNull);
      expect(chat.page.draftAttachments, [file]);
      expect(chat.composerError, contains(tooManyAttachments));
      chat.goBack();
      expect(chat.activeConversationId, 'trip');
      expect(chat.page.draftAttachments, hasLength(maxAttachmentCount));
    });

    test('should open a new chat for text-only content', () async {
      final stack = await TestChatStack.open();
      addTearDown(stack.dispose);

      stack.controller.routeSharedContent(SharedContent(text: 'hello'));

      expect(stack.controller.activeConversationId, isNull);
      expect(stack.controller.page.share?.text, 'hello');
      expect(stack.controller.page.draft, isEmpty);
      expect(stack.controller.page.draftAttachments, isEmpty);
    });

    test('should keep file-only content in a new chat draft', () async {
      final stack = await TestChatStack.open();
      addTearDown(stack.dispose);
      final file = OutgoingAttachment(
        name: 'note.txt',
        mimeType: 'text/plain',
        bytes: Uint8List.fromList([1, 2]),
      );

      stack.controller.routeSharedContent(SharedContent(attachments: [file]));

      expect(stack.controller.page.draft, isEmpty);
      expect(stack.controller.page.draftAttachments, [file]);
    });

    test('should preserve both text and files from shared content', () async {
      final stack = await TestChatStack.open();
      addTearDown(stack.dispose);
      final file = OutgoingAttachment(
        name: 'photo.png',
        mimeType: 'image/png',
        bytes: Uint8List.fromList([3, 4, 5]),
      );

      stack.controller.routeSharedContent(
        SharedContent(text: 'caption', attachments: [file]),
      );

      expect(
        stack.controller.page.share?.message('Explain'),
        'Explain\n\ncaption',
      );
      expect(stack.controller.page.draftAttachments, [file]);
    });

    test('should preserve very short and very long shared text', () async {
      final stack = await TestChatStack.open();
      addTearDown(stack.dispose);
      final longText = List.filled(maxOutgoingMessageTextBytes, 'x').join();

      stack.controller.routeSharedContent(SharedContent(text: 'x'));
      expect(stack.controller.page.share?.message(''), 'x');
      stack.controller.startNewConversation();
      stack.controller.routeSharedContent(SharedContent(text: longText));

      expect(stack.controller.page.share?.message(''), longText);
    });

    test(
      'should preserve a destination draft when adding shared content',
      () async {
        final stack = await TestChatStack.open();
        addTearDown(stack.dispose);
        final existing = OutgoingAttachment(
          name: 'existing.txt',
          mimeType: 'text/plain',
          bytes: Uint8List.fromList([7]),
        );
        final shared = OutgoingAttachment(
          name: 'shared.txt',
          mimeType: 'text/plain',
          bytes: Uint8List.fromList([8, 9]),
        );
        stack.controller.openConversation('target');
        stack.controller.page
          ..draft = 'already written'
          ..draftAttachments = [existing];

        stack.controller.routeSharedContent(
          SharedContent(
            text: 'shared text',
            attachments: [shared],
            conversationId: 'target',
          ),
        );

        expect(stack.controller.page.draft, 'already written');
        expect(stack.controller.page.share?.text, 'shared text');
        expect(stack.controller.page.draftAttachments, [existing, shared]);
      },
    );
  });
}
