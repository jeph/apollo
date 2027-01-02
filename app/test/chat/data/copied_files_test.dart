import 'dart:io';

import 'package:apollo/chat/data/copied_files.dart';
import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('copied');

  Future<List<OutgoingAttachment>?> read(Object? copied) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => copied);
    final found = await readCopiedFiles(channel);
    return found == null
        ? null
        : await readAttachments(found.files, const [], source: found.source);
  }

  group('Copied files', () {
    test('should be a file with its name', () async {
      final folder = await Directory.systemTemp.createTemp();
      addTearDown(() => folder.delete(recursive: true));
      final file = File('${folder.path}/Über uns #1.txt');
      await file.writeAsString('Hello');

      final files = await read([
        {'path': file.path, 'folder': false},
      ]);

      expect(files!.single.name, 'Über uns #1.txt');
      expect(files.single.bytes, 'Hello'.codeUnits);
    });

    test('should be a picture that shows in the chat', () async {
      final picture = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
      ]);

      final files = await read(picture);

      expect(files!.single.inlineImage, isTrue);
      expect(files.single.mimeType, 'image/png');
    });

    test('should refuse a folder', () async {
      await expectLater(
        read([
          {'path': '/Applications', 'folder': true},
        ]),
        throwsA(
          isA<AttachmentSelectionException>().having(
            (error) => error.message,
            'message',
            foldersNotAttachable,
          ),
        ),
      );
    });

    test('should be none when text was copied', () async {
      expect(await read(null), isNull);
    });
  });
}
