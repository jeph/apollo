import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/voice_playback.dart';
import 'package:apollo/chat/domain/voice_recorder.dart';
import 'package:apollo/chat/presentation/attachments/attachment_card.dart';
import 'package:apollo/chat/presentation/attachments/attachment_drop_target.dart';
import 'package:apollo/chat/presentation/attachments/attachment_scope.dart';
import 'package:apollo/desktop/domain/file_drag.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';

final class _Playback implements VoicePlayback, VoiceTrack {
  final _positions = StreamController<Duration>.broadcast();
  final _playing = StreamController<bool>.broadcast();

  @override
  Duration get duration => const Duration(seconds: 12);
  @override
  List<double> get samples => const [0, 0, 0, 0.5, 1, 0.75, 0.9];
  @override
  Stream<Duration> get positions => _positions.stream;
  @override
  Stream<bool> get playing => _playing.stream;
  @override
  Future<VoiceTrack> open(Uint8List bytes) async => this;
  @override
  Future<void> play() async => _playing.add(true);
  @override
  Future<void> pause() async => _playing.add(false);
  @override
  Future<void> seek(Duration position) async => _positions.add(position);
  @override
  Future<void> close() async {
    await _playing.close();
    await _positions.close();
  }
}

final class _Microphone implements VoiceRecorder, VoiceRecording {
  final clip = OutgoingAttachment(
    name: 'voice-123.m4a',
    mimeType: 'audio/mp4',
    bytes: Uint8List.fromList([7, 9, 1]),
  );

  @override
  Future<({VoiceRecording? recording, MicrophoneAccess access})>
  start() async => (recording: this, access: MicrophoneAccess.enabled);

  @override
  Future<OutgoingAttachment> finish() async => clip;

  @override
  Future<void> cancel() async => throw StateError('Unexpected cancellation');
}

final class _Files implements AttachmentFiles {
  final captures = <OutgoingAttachment>[];
  final photos = <OutgoingAttachment>[];
  final documents = <OutgoingAttachment>[];
  final saved = <OutgoingAttachment>[];
  List<OutgoingAttachment>? copied;
  AttachmentSelectionException? error;
  bool cancelSave = false;

  @override
  Future<List<OutgoingAttachment>> pick(
    AttachmentSource source,
    List<OutgoingAttachment> existing,
  ) async {
    if (error case final failure?) throw failure;
    return switch (source) {
      AttachmentSource.camera || AttachmentSource.screenshot => captures,
      AttachmentSource.photos => photos,
      AttachmentSource.files => documents,
    };
  }

  @override
  Future<List<OutgoingAttachment>?> paste(
    List<OutgoingAttachment> existing,
  ) async => error == null ? copied : throw error!;

  @override
  Future<bool> save({
    required String name,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    if (cancelSave) return false;
    saved.add(OutgoingAttachment(name: name, mimeType: mimeType, bytes: bytes));
    return true;
  }
}

void main() {
  group('Chat attachments', () {
    late TestChatStack stack;
    late _Files files;
    final microphone = _Microphone();
    const desktop = TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
    });
    final input = find.byKey(const ValueKey('chat-composer-input'));
    final attach = find.byTooltip('Attach photos or files');
    const skillText = '---\nname: calendar\n---\n# Find free time';
    final skill = OutgoingAttachment(
      name: 'SKILL.md',
      mimeType: 'text/markdown',
      bytes: utf8.encode(skillText),
    );
    final photo = OutgoingAttachment(
      name: 'sunrise.png',
      mimeType: 'image/png',
      inlineImage: true,
      bytes: base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42m'
        'Nk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
    );
    final imageFile = OutgoingAttachment(
      name: photo.name,
      mimeType: photo.mimeType,
      bytes: photo.bytes,
    );
    final received = ChatAttachment(
      id: 'd39bf9ce67dd4a5ca8a35c6ab346ea15',
      name: skill.name,
      mimeType: skill.mimeType,
      sizeBytes: skill.bytes.length,
    );

    setUp(usePhoneSize);
    setUp(() async {
      stack = await TestChatStack.open();
      files = _Files();
    });

    Future<void> launch(
      WidgetTester tester, {
      OpenPdf? openPdf,
      Stream<FileDrag>? drags,
    }) async {
      await tester.pumpWidget(
        AttachmentScope(
          files: files,
          openPdf: openPdf ?? (_) async => throw StateError('No PDF expected'),
          recorder: microphone,
          playback: _Playback(),
          download: stack.controller.downloadAttachment,
          videos: VideoFiles(
            open: (file, _) async => throw const FileSystemException('Offline'),
            save: (_, _) async => throw StateError('No file available'),
            poster: (_) => null,
            remember: (_, _) => throw StateError('No frame available'),
            temporaryDirectory: () async => Directory.systemTemp,
          ),
          child: drags == null
              ? buildChatShell(stack)
              : FileDragScope(drags: drags, child: buildChatShell(stack)),
        ),
      );
      await settleLiveStreams(tester);
    }

    Future<void> drag(WidgetTester tester, String event, Object? data) async {
      const channel = MethodChannel('desktop_drop');
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(event, data)),
        null,
      );
      await tester.pump();
    }

    Future<void> pick(WidgetTester tester, String source) async {
      await tester.tap(attach);
      await tester.pumpAndSettle();
      await tester.tap(find.text(source));
      await tester.pumpAndSettle();
    }

    Future<void> receive(
      WidgetTester tester,
      List<ChatAttachment> attachments,
    ) async {
      stack.controller.openConversation('calendar');
      stack.gatewayClient.emitEvent(
        ChatIncomingMessageEvent(
          IncomingChatMessage(
            conversationId: 'calendar',
            serverMessageId: 1,
            role: ChatMessageRole.assistant,
            content: '',
            createdAt: stack.clock.now(),
            attachments: attachments,
          ),
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);
    }

    testWidgets('should send an attachment without adding a busy command', (
      tester,
    ) async {
      await launch(tester);
      stack.controller.openConversation('calendar');
      await settleLiveStreams(tester);
      files.documents.add(skill);
      await pick(tester, 'Files');
      stack.gatewayClient.emitEvent(
        const ChatTurnEvent(
          conversationId: 'calendar',
          status: ChatTurnStatus.started,
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);
      expect(find.byTooltip('Stop response'), findsNothing);
      await tester.tap(find.byTooltip('Send message'));
      await settleLiveStreams(tester, settleAnimations: false);

      final sent = stack.gatewayClient.sentMessages.single;
      expect(sent.text, isEmpty);
      expect(sent.attachments, [skill]);
      expect(find.byTooltip('Stop response'), findsOneWidget);
    });

    final inline = ChatAttachment(
      id: 'a39bf9ce67dd4a5ca8a35c6ab346ea15',
      name: photo.name,
      mimeType: photo.mimeType,
      sizeBytes: photo.bytes.length,
      inlineImage: true,
    );

    final preview = find.descendant(
      of: find.byType(AttachmentCard),
      matching: find.byWidgetPredicate(
        (widget) => widget is RawImage && widget.image != null,
      ),
    );

    Future<void> waitForPreview(WidgetTester tester, {int count = 1}) async {
      for (var i = 0; i < 50 && preview.evaluate().length < count; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
      }
      expect(preview, findsNWidgets(count));
    }

    testWidgets(
      'should preview photos and image files and save after disconnect',
      (tester) async {
        final file = ChatAttachment(
          id: received.id,
          name: 'original.png',
          mimeType: photo.mimeType,
          sizeBytes: photo.bytes.length,
        );
        stack.gatewayClient.downloads[inline.id] = photo.bytes;
        stack.gatewayClient.downloads[file.id] = photo.bytes;
        await launch(tester);
        await receive(tester, [inline, file]);
        await waitForPreview(tester, count: 2);
        stack.gatewayClient.downloads.clear();
        await tester.tap(find.byTooltip('Download original.png'));
        await tester.pumpAndSettle();
        expect(files.saved.single.bytes, photo.bytes);
        expect(files.saved.single.name, file.name);
        files.saved.clear();
        await tester.tap(preview.first);
        await tester.pumpAndSettle();
        expect(find.byType(InteractiveViewer), findsOneWidget);
        expect(find.text(photo.name), findsOneWidget);
        await tester.tap(find.byTooltip('Save file'));
        await tester.pumpAndSettle();
        expect(files.saved, [imageFile]);
      },
    );

    testWidgets('should download the original document directly from chat', (
      tester,
    ) async {
      stack.gatewayClient.downloads[received.id] = skill.bytes;
      await launch(tester);
      await receive(tester, [received]);
      await tester.tap(find.byTooltip('Download SKILL.md'));
      await tester.pumpAndSettle();
      expect(files.saved, [skill]);
      expect(find.text(skillText), findsNothing);
    });

    testWidgets('should preview SVG attachments and save the original file', (
      tester,
    ) async {
      final svg = OutgoingAttachment(
        name: 'diagram.svg',
        mimeType: 'image/svg+xml',
        bytes: utf8.encode(
          '<svg xmlns="http://www.w3.org/2000/svg" width="80" height="40"> '
          '<rect width="80" height="40" fill="#ffcc00"/></svg>',
        ),
      );
      final file = ChatAttachment(
        id: received.id,
        name: svg.name,
        mimeType: svg.mimeType,
        sizeBytes: svg.bytes.length,
      );
      stack.gatewayClient.downloads[file.id] = svg.bytes;

      await launch(tester);
      await receive(tester, [file]);
      await tester.pumpAndSettle();
      expect(find.byType(SvgPicture), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(AttachmentCard),
          matching: find.text(svg.name),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.byType(SvgPicture), findsOneWidget);
      await tester.tap(find.byTooltip('Save file'));
      await tester.pumpAndSettle();
      expect(files.saved, [svg]);
    });

    testWidgets('should preview PDFs in the full-screen viewer', (
      tester,
    ) async {
      final pdf = ChatAttachment(
        id: received.id,
        name: 'report.pdf',
        mimeType: 'application/pdf',
        sizeBytes: 3,
      );
      stack.gatewayClient.downloads[pdf.id] = Uint8List.fromList([1, 2, 3]);

      await launch(
        tester,
        openPdf: (_) async => (
          page: (_) async => (count: 1, bytes: photo.bytes),
          close: () async {},
        ),
      );
      await receive(tester, [pdf]);
      await tester.tap(find.bySemanticsLabel(RegExp('View ${pdf.name}')));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.tap(find.byTooltip('Save file'));
      await tester.pumpAndSettle();
      expect(files.saved.single.name, pdf.name);
    });

    for (final (name, type) in [
      ('movie.MOV', 'video/quicktime'),
      ('clip.mp4', 'video/mp4'),
      ('movie.MP4', 'application/octet-stream'),
    ]) {
      testWidgets('should let me retry and download an offline $name', (
        tester,
      ) async {
        final file = ChatAttachment(
          id: received.id,
          name: name,
          mimeType: type,
          sizeBytes: 30,
        );
        await launch(tester);
        await receive(tester, [file]);
        await tester.tap(find.bySemanticsLabel(RegExp('View $name')));
        await tester.pumpAndSettle();
        expect(find.text('Couldn’t download this video.'), findsOneWidget);
        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();
        expect(find.text('Couldn’t download this video.'), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Download $name'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Couldn’t save'), findsOneWidget);
      });
    }

    testWidgets('should reopen a photo and document without Hermes', (
      tester,
    ) async {
      stack.gatewayClient.downloads
        ..[inline.id] = photo.bytes
        ..[received.id] = skill.bytes;
      await launch(tester);
      await receive(tester, [inline, received]);
      await waitForPreview(tester);
      await stack.conversations.updateTitle('calendar', title: 'Calendar');
      await tester.tap(find.text(skill.name));
      await tester.pumpAndSettle();
      expect(find.text(skillText), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('New conversation'));
      await settleLiveStreams(tester);
      expect(preview, findsNothing);
      stack.gatewayClient.downloads.clear();
      stack.gatewayClient.emitConnectionState(
        ChatGatewayConnectionState.disconnected,
      );
      await settleLiveStreams(tester);

      await tester.tap(find.text('Calendar'));
      await settleLiveStreams(tester);
      await waitForPreview(tester);
      await tester.tap(find.text(skill.name));
      await tester.pumpAndSettle();
      expect(find.text(skillText), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await settleLiveStreams(tester);
    });

    testWidgets('should open the inline photo on a desktop click', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1100, 720);
      stack.gatewayClient.downloads[inline.id] = photo.bytes;
      await launch(tester);
      await receive(tester, [inline]);
      await waitForPreview(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.down(tester.getCenter(preview));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.tap(find.byTooltip('Save file'));
      await tester.pumpAndSettle();
      expect(files.saved, [imageFile]);
    }, variant: desktop);

    testWidgets('should retry an unavailable inline image from its card', (
      tester,
    ) async {
      await launch(tester);
      await receive(tester, [inline]);
      stack.gatewayClient.downloads[inline.id] = photo.bytes;
      await tester.tap(
        find.descendant(
          of: find.byType(AttachmentCard),
          matching: find.text(photo.name),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.tap(find.byTooltip('Save file'));
      await tester.pumpAndSettle();
      expect(files.saved, [imageFile]);
    });

    testWidgets('should preserve a queued file and photo when resending', (
      tester,
    ) async {
      await launch(tester);
      stack.controller.openConversation('calendar');
      await settleLiveStreams(tester);
      stack.gatewayClient.emitEvent(
        ChatPendingMessageEvent(
          PendingChatMessage(
            conversationId: 'calendar',
            clientMessageId: 'calendar-file',
            text: 'Check my calendar',
            isQueued: true,
            attachments: [received, inline],
          ),
        ),
      );
      await settleLiveStreams(tester);
      await tester.tap(find.byTooltip('Edit queued message'));
      await settleLiveStreams(tester);
      expect(stack.gatewayClient.cancelledMessageIds, isEmpty);
      expect(find.text('Attachment unavailable'), findsOneWidget);
      stack.gatewayClient.downloads[received.id] = skill.bytes;
      stack.gatewayClient.downloads[inline.id] = photo.bytes;
      await tester.tap(find.byTooltip('Edit queued message'));
      await settleLiveStreams(tester);
      expect(find.byTooltip('Remove SKILL.md'), findsOneWidget);
      expect(
        tester.widget<TextField>(input).controller!.text,
        'Check my calendar',
      );
      await tester.enterText(input, 'Check tomorrow');
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await settleLiveStreams(tester, settleAnimations: false);
      await waitForPreview(tester);
      final sent = stack.gatewayClient.sentMessages.single;
      expect(sent.text, 'Check tomorrow');
      expect(sent.attachments, [skill, photo]);
    });

    testWidgets('should name a file that uploads while Hermes is working', (
      tester,
    ) async {
      files.documents.add(skill);
      await launch(tester);
      stack.controller.openConversation('calendar');
      stack.gatewayClient.emitEvent(
        const ChatTurnEvent(
          conversationId: 'calendar',
          status: ChatTurnStatus.started,
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);
      await pick(tester, 'Files');
      final receipt = Completer<ChatSendReceipt>();
      stack.gatewayClient.onSendMessage = (_) => receipt.future;
      await tester.tap(find.byTooltip('Send message'));
      await settleLiveStreams(tester, settleAnimations: false);

      expect(find.text('Sending'), findsOneWidget);
      expect(find.text('SKILL.md'), findsOneWidget);
      expect(find.byTooltip('Remove SKILL.md'), findsNothing);
      receipt.complete(ChatSendReceipt(deduplicated: false));
      await settleLiveStreams(tester, settleAnimations: false);
    });

    testWidgets('should preview both copies when sending the same image '
        'through Photos and Files', (tester) async {
      files.photos.add(photo);
      files.documents.add(imageFile);
      await launch(tester);
      await pick(tester, 'Photos');
      await pick(tester, 'Files');
      await tester.tap(find.byTooltip('Send message'));
      await settleLiveStreams(tester, settleAnimations: false);

      await waitForPreview(tester, count: 2);
      expect(stack.gatewayClient.sentMessages.single.attachments, [
        photo,
        imageFile,
      ]);
    });

    Future<void> insertFromKeyboard(
      WidgetTester tester, {
      required String mimeType,
      required List<int>? bytes,
    }) async {
      await tester.showKeyboard(input);
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.textInput.name,
        SystemChannels.textInput.codec.encodeMethodCall(
          MethodCall('TextInputClient.performAction', [
            -1,
            'TextInputAction.commitContent',
            {
              'mimeType': mimeType,
              'uri': 'content://keyboard/1',
              'data': ?bytes,
            },
          ]),
        ),
        null,
      );
      await settleLiveStreams(tester, settleAnimations: false);
    }

    testWidgets('should attach images and GIFs from the keyboard', (
      tester,
    ) async {
      final gif = [...ascii.encode('GIF89a'), 1, 0, 1, 0, 0, 0, 0];
      await launch(tester);
      await insertFromKeyboard(
        tester,
        mimeType: 'image/png',
        bytes: photo.bytes,
      );
      await insertFromKeyboard(tester, mimeType: 'image/gif', bytes: gif);
      await tester.tap(find.byTooltip('Send message'));
      await settleLiveStreams(tester, settleAnimations: false);

      final sent = stack.gatewayClient.sentMessages.single.attachments;
      expect(
        [for (final file in sent) (file.name, file.mimeType, file.inlineImage)],
        [('image.png', 'image/png', true), ('image.gif', 'image/gif', true)],
      );
      expect(sent.first.bytes, photo.bytes);
    });

    testWidgets('should say when the keyboard has no image to give', (
      tester,
    ) async {
      await launch(tester);
      await insertFromKeyboard(tester, mimeType: 'image/gif', bytes: null);

      expect(
        find.text('Couldn’t get this image from the keyboard. Try again.'),
        findsOneWidget,
      );
    });

    testWidgets('should offer camera, photos and files on mobile', (
      tester,
    ) async {
      await launch(tester);
      await tester.tap(attach);
      await tester.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      expect(find.text('Screenshot'), findsNothing);
      expect(
        find.descendant(of: sheet, matching: find.text('Take photo')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Photos')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Files')),
        findsOneWidget,
      );
    });

    testWidgets(
      'should keep a captured photo in the draft until sent with its caption',
      (tester) async {
        files.captures.add(photo);
        await launch(tester);
        await tester.enterText(input, 'Sunrise');
        await pick(tester, 'Take photo');
        expect(find.byTooltip('Remove sunrise.png'), findsOneWidget);
        expect(stack.gatewayClient.sentMessages, isEmpty);
        expect(files.saved, isEmpty);

        await tester.tap(find.byTooltip('Send message'));
        await settleLiveStreams(tester, settleAnimations: false);
        await waitForPreview(tester);
        expect(find.byTooltip('Download sunrise.png'), findsOneWidget);
        expect(stack.gatewayClient.sentMessages, [
          RecordedChatSend(
            conversationId: 'conv-1',
            clientMessageId: 'msg-1',
            text: 'Sunrise',
            attachments: [photo],
          ),
        ]);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.iOS,
      }),
    );

    testWidgets(
      'should keep the caption and file when the camera is cancelled',
      (tester) async {
        files.documents.add(skill);
        await launch(tester);
        await tester.enterText(input, 'Review this');
        await pick(tester, 'Files');
        await pick(tester, 'Take photo');
        await tester.tap(find.byTooltip('Send message'));
        await settleLiveStreams(tester);
        expect(stack.gatewayClient.sentMessages, [
          RecordedChatSend(
            conversationId: 'conv-1',
            clientMessageId: 'msg-1',
            text: 'Review this',
            attachments: [skill],
          ),
        ]);
      },
    );

    testWidgets(
      'should open above the desktop button and dismiss without picking',
      (tester) async {
        tester.view.physicalSize = const Size(1100, 720);
        await launch(tester);
        await tester.enterText(input, 'Draft');
        await tester.tap(attach);
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.text('Take photo'), findsNothing);
        expect(find.text('Photos'), findsOneWidget);
        expect(
          tester.getBottomLeft(find.text('Files')).dy,
          lessThan(tester.getTopLeft(attach).dy),
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Files'), findsNothing);
        expect(find.text('Draft'), findsOneWidget);
      },
      variant: desktop,
    );

    testWidgets('should allow more photos after removing a file at the count '
        'limit', (tester) async {
      files.documents.addAll(List.filled(maxAttachmentCount - 1, skill));
      files.photos.add(photo);
      await launch(tester);
      await pick(tester, 'Files');
      await pick(tester, 'Photos');
      await tester.tap(attach);
      await tester.pumpAndSettle();
      expect(find.text('Photos'), findsNothing);
      await tester.tap(find.byTooltip('Remove SKILL.md').first);
      await tester.pumpAndSettle();
      await pick(tester, 'Photos');
      expect(find.byTooltip('Remove sunrise.png'), findsNWidgets(2));
    });

    testWidgets(
      'should block picking and dropping at the combined byte limit',
      (tester) async {
        tester.view.physicalSize = const Size(1100, 720);
        files.photos.add(photo);
        files.documents.add(
          OutgoingAttachment(
            name: 'archive.zip',
            mimeType: 'application/zip',
            bytes: Uint8List(maxAttachmentBytes - photo.bytes.length),
          ),
        );
        await launch(tester);
        await pick(tester, 'Photos');
        await pick(tester, 'Files');
        await tester.tap(attach);
        await tester.pumpAndSettle();
        expect(find.text('Files'), findsNothing);
        final center = tester.getCenter(input);
        await drag(tester, 'entered', [center.dx, center.dy]);
        expect(find.text('Drop files to attach'), findsNothing);
        await drag(tester, 'performOperation', ['/extra.txt']);
        expect(find.text(attachmentsTooLarge), findsNothing);
        await tester.tap(find.byTooltip('Remove archive.zip'));
        await tester.pumpAndSettle();
        await pick(tester, 'Files');
        expect(find.byTooltip('Remove archive.zip'), findsOneWidget);
      },
      variant: desktop,
    );

    testWidgets(
      'should ignore outside drops and preserve the draft on overflow',
      (tester) async {
        tester.view.physicalSize = const Size(1100, 720);
        files.documents.add(skill);
        await launch(tester);
        await pick(tester, 'Files');
        await tester.enterText(input, 'Review this');
        final center = tester.getCenter(input);
        final overInput = [center.dx, center.dy];
        final hint = find.text('Drop files to attach');
        final paths = List.generate(maxAttachmentCount, (i) => '/notes-$i.txt');
        await drag(tester, 'entered', overInput);
        expect(hint, findsOneWidget);
        await drag(tester, 'updated', [center.dx, center.dy - 150]);
        expect(hint, findsNothing);
        await drag(tester, 'performOperation', paths);
        expect(find.text(tooManyAttachments), findsNothing);

        await drag(tester, 'entered', overInput);
        await drag(tester, 'performOperation', paths);
        await tester.pumpAndSettle();
        expect(hint, findsNothing);
        expect(find.text(tooManyAttachments), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await settleLiveStreams(tester);
        expect(stack.gatewayClient.sentMessages, [
          RecordedChatSend(
            conversationId: 'conv-1',
            clientMessageId: 'msg-1',
            text: 'Review this',
            attachments: [skill],
          ),
        ]);
      },
      variant: desktop,
    );

    testWidgets('should take a drop only from its own window', (tester) async {
      final drags = StreamController<FileDrag>.broadcast();
      addTearDown(drags.close);
      await launch(tester, drags: drags.stream);
      final hint = find.text('Drop files to attach');
      final center = tester.getCenter(input);
      final here = (x: center.dx, y: center.dy);

      await drag(tester, 'entered', [here.x, here.y]);
      expect(hint, findsNothing);

      drags.add(FileDragMoved(here));
      await tester.pump();
      await tester.pump();
      expect(hint, findsOneWidget);

      const folder = (path: '/Photos', isFolder: true);
      drags.add(FilesDropped((x: here.x, y: here.y - 200), [folder]));
      await tester.pumpAndSettle();
      expect(hint, findsNothing);
      expect(find.text(foldersNotAttachable), findsNothing);

      drags.add(FilesDropped(here, [folder]));
      await tester.pumpAndSettle();
      expect(find.text(foldersNotAttachable), findsOneWidget);
    }, variant: desktop);

    group('a paste', () {
      const mac = TargetPlatformVariant({TargetPlatform.macOS});

      Future<void> paste(WidgetTester tester) async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async => switch (call.method) {
            'Clipboard.getData' => {'text': 'sunrise.png'},
            'Clipboard.hasStrings' => {'value': true},
            _ => null,
          },
        );
        await launch(tester);
        await tester.tap(input);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
        await tester.pumpAndSettle();
      }

      testWidgets('should attach a copied file instead of its name', (
        tester,
      ) async {
        files.copied = [photo];
        await paste(tester);

        expect(find.byTooltip('Remove sunrise.png'), findsOneWidget);
        expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      }, variant: mac);

      testWidgets('should bring text when no file was copied', (tester) async {
        await paste(tester);

        expect(find.text('sunrise.png'), findsOneWidget);
      }, variant: mac);

      testWidgets('should say why a file cannot be attached', (tester) async {
        files.error = const AttachmentSelectionException(foldersNotAttachable);
        await paste(tester);

        expect(find.text(foldersNotAttachable), findsOneWidget);
        expect(find.text('sunrise.png'), findsNothing);
      }, variant: mac);
    });

    testWidgets('should retry an unavailable memo and play it inline', (
      tester,
    ) async {
      await launch(tester);
      stack.controller.openConversation('calendar');
      final memo = ChatAttachment(
        id: received.id,
        name: microphone.clip.name,
        mimeType: microphone.clip.mimeType,
        sizeBytes: microphone.clip.bytes.length,
      );
      stack.gatewayClient.emitEvent(
        ChatIncomingMessageEvent(
          IncomingChatMessage(
            conversationId: 'calendar',
            serverMessageId: 1,
            role: ChatMessageRole.user,
            content: '',
            createdAt: stack.clock.now(),
            attachments: [memo],
          ),
        ),
      );
      await settleLiveStreams(tester);
      stack.gatewayClient.downloads[memo.id] = microphone.clip.bytes;
      await tester.tap(find.byTooltip('Retry voice message'));
      await tester.pumpAndSettle();
      expect(find.text(memo.name), findsNothing);
      expect(find.text('0:12'), findsOneWidget);
      await tester.tap(find.byTooltip('Play voice message'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Voice message position'));
      await tester.pumpAndSettle();
      expect(find.text('0:06'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Playback speed')), findsNothing);
      expect(find.byTooltip('Mute'), findsNothing);
      await tester.tap(find.byTooltip('Pause voice message'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Play voice message'), findsOneWidget);
      expect(find.text('0:06'), findsOneWidget);
    });

    testWidgets(
      'should record between desktop clicks and send on the second click',
      (tester) async {
        tester.view.physicalSize = const Size(1100, 720);
        await launch(tester);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        final mic = tester.getCenter(
          find.bySemanticsLabel('Click to record a voice message'),
        );
        await mouse.down(mic);
        await mouse.up();
        await tester.pump(const Duration(seconds: 1));
        expect(stack.gatewayClient.sentMessages, isEmpty);
        final stop = find.bySemanticsLabel('Stop and send voice message');
        await mouse.down(tester.getCenter(stop));
        await mouse.up();
        await settleLiveStreams(tester);
        expect(stack.gatewayClient.sentMessages, [
          RecordedChatSend(
            conversationId: 'conv-1',
            clientMessageId: 'msg-1',
            text: '',
            attachments: [microphone.clip],
          ),
        ]);
      },
      variant: desktop,
    );

    testWidgets(
      'should send on release after removing text and files',
      (tester) async {
        files.documents.add(skill);
        await launch(tester);
        final mic = find.bySemanticsLabel('Hold to record a voice message');
        await tester.enterText(find.byType(TextField), 'Caption');
        await tester.pump();
        expect(mic, findsNothing);
        await pick(tester, 'Files');
        await tester.enterText(find.byType(TextField), '');
        await tester.pump();
        expect(find.byTooltip('Send message'), findsOneWidget);
        await tester.tap(find.byTooltip('Remove SKILL.md'));
        await tester.pumpAndSettle();
        final hold = await tester.startGesture(tester.getCenter(mic));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(stack.gatewayClient.sentMessages, isEmpty);
        await hold.up();
        await settleLiveStreams(tester);
        expect(stack.gatewayClient.sentMessages, [
          RecordedChatSend(
            conversationId: 'conv-1',
            clientMessageId: 'msg-1',
            text: '',
            attachments: [microphone.clip],
          ),
        ]);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.iOS,
        TargetPlatform.android,
      }),
    );

    testWidgets('should reveal the next photo beside a long filename', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      final document = OutgoingAttachment(
        name: 'Calendar notes for the international planning meeting.md',
        mimeType: skill.mimeType,
        bytes: skill.bytes,
      );
      files.documents.add(document);
      files.photos.add(photo);
      await launch(tester);
      await pick(tester, 'Files');
      final cards = find.byType(AttachmentCard);
      final single = tester.getRect(cards);

      await pick(tester, 'Photos');
      await waitForPreview(tester);

      final thumbnail = tester.getRect(preview);
      expect(thumbnail.left, greaterThan(tester.getRect(cards.first).right));
      expect(thumbnail.right, lessThanOrEqualTo(single.right));
      await tester.drag(cards.first, const Offset(-250, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove sunrise.png'));
      await tester.pumpAndSettle();
      expect(tester.getRect(cards), single);
    });

    testWidgets('should send only remaining files without a caption', (
      tester,
    ) async {
      files.documents.add(skill);
      files.photos.add(photo);
      await launch(tester);
      await pick(tester, 'Files');
      await pick(tester, 'Photos');
      await tester.tap(find.byTooltip('Remove SKILL.md'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('sunrise.png'));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Send message'));
      await settleLiveStreams(tester, settleAnimations: false);
      await waitForPreview(tester);
      expect(stack.gatewayClient.sentMessages, [
        RecordedChatSend(
          conversationId: 'conv-1',
          clientMessageId: 'msg-1',
          text: '',
          attachments: [photo],
        ),
      ]);
      expect(find.byTooltip('Remove sunrise.png'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('View sunrise.png')), findsOneWidget);
    });

    testWidgets(
      'should preserve the draft when picking fails or is cancelled',
      (tester) async {
        files.documents.add(skill);
        await launch(tester);
        await receive(tester, [received]);
        await tester.enterText(find.byType(TextField), 'Review this');
        await pick(tester, 'Files');
        files.error = const AttachmentSelectionException('Too large');
        await pick(tester, 'Photos');
        expect(find.text('Too large'), findsOneWidget);
        files.error = null;
        await pick(tester, 'Photos');
        await tester.tap(find.byTooltip('Send message'));
        await settleLiveStreams(tester);
        expect(stack.gatewayClient.sentMessages, [
          RecordedChatSend(
            conversationId: 'calendar',
            clientMessageId: 'msg-1',
            text: 'Review this',
            attachments: [skill],
          ),
        ]);
        expect(find.byTooltip('Remove SKILL.md'), findsNothing);
      },
    );

    testWidgets(
      'should retry a failed download and save the exact skill source',
      (tester) async {
        await launch(tester);
        await receive(tester, [received]);
        await tester.tap(find.bySemanticsLabel(RegExp('View SKILL.md')));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Save file'), findsNothing);
        stack.gatewayClient.downloads[received.id] = skill.bytes;
        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();
        expect(find.text(skillText), findsOneWidget);
        files.cancelSave = true;
        await tester.tap(find.byTooltip('Save file'));
        await tester.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
        files.cancelSave = false;
        await tester.tap(find.byTooltip('Save file'));
        await tester.pumpAndSettle();
        expect(files.saved, [skill]);
        expect(find.text('Saved'), findsOneWidget);
      },
    );

    testWidgets(
      'should keep save accessible for binary files at large text sizes',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final binary = OutgoingAttachment(
          name: 'résumé — quarterly financial projections 2027 + archive.zip',
          mimeType: 'application/zip',
          bytes: Uint8List.fromList([80, 75, 3, 4]),
        );
        files.documents.add(binary);
        await launch(tester);
        await pick(tester, 'Files');
        await tester.tap(find.text(binary.name));
        await tester.pumpAndSettle();
        expect(find.textContaining('No preview available'), findsOneWidget);
        await tester.tap(find.byTooltip('Save file'));
        await tester.pumpAndSettle();
        expect(files.saved, [binary]);
      },
    );

    group('of a look at the screen', () {
      ActivityStep look() => ActivityStep(
        stepId: 'look',
        kind: ActivityStepKind.tool,
        status: ActivityStepStatus.completed,
        toolName: 'look_at_screen',
        result: jsonEncode({
          'app': 'Chrome',
          'attachment_id': inline.id,
          'size_bytes': photo.bytes.length,
        }),
      );

      Future<void> receiveLook(WidgetTester tester) async {
        stack.controller.openConversation('calendar');
        stack.gatewayClient.emitEvent(
          ChatIncomingMessageEvent(
            IncomingChatMessage(
              conversationId: 'calendar',
              serverMessageId: 1,
              role: ChatMessageRole.assistant,
              content: 'It is a tram.',
              createdAt: stack.clock.now(),
              steps: [look()],
            ),
          ),
        );
        await settleLiveStreams(tester, settleAnimations: false);
        await tester.tap(find.text('Done · 1 step'));
        await tester.pump(const Duration(milliseconds: 300));
      }

      testWidgets(
        'should open from an answered chat',
        (tester) async {
          stack.gatewayClient.downloads[inline.id] = photo.bytes;
          await launch(tester);
          await receiveLook(tester);
          await tester.tap(find.text('Looked at Chrome'));
          await tester.pumpAndSettle();
          expect(find.byType(InteractiveViewer), findsOneWidget);
          await tester.tap(find.byTooltip('Save file'));
          await tester.pumpAndSettle();
          expect(files.saved.single.name, 'Screenshot.jpg');
          expect(files.saved.single.bytes, photo.bytes);
        },
        variant: const TargetPlatformVariant({
          TargetPlatform.android,
          TargetPlatform.iOS,
          TargetPlatform.macOS,
          TargetPlatform.windows,
        }),
      );

      testWidgets('should open while Hermes still works', (tester) async {
        stack.gatewayClient.downloads[inline.id] = photo.bytes;
        await launch(tester);
        stack.controller.openConversation('calendar');
        stack.gatewayClient
          ..emitEvent(
            const ChatTurnEvent(
              conversationId: 'calendar',
              status: ChatTurnStatus.started,
            ),
          )
          ..emitEvent(ChatStepEvent(conversationId: 'calendar', step: look()));
        await settleLiveStreams(tester, settleAnimations: false);
        await tester.tap(find.text('Looked at Chrome'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.byKey(const ValueKey('activity-step-row-look')));
        await tester.pumpAndSettle();
        expect(find.byType(InteractiveViewer), findsOneWidget);
      });

      testWidgets('should explain when it is gone', (tester) async {
        stack.gatewayClient.downloadError =
            const ChatAttachmentUnavailableException('Attachment not found.');
        await launch(tester);
        await receiveLook(tester);
        await tester.tap(find.text('Looked at Chrome'));
        await tester.pumpAndSettle();
        expect(
          find.text('Hermes can no longer provide this file.'),
          findsOneWidget,
        );
      });
    });
  });
}
