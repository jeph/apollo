import 'dart:io';

import 'package:apollo/chat/data/native_attachment_files.dart';
import 'package:apollo/chat/data/system_chat_clock.dart';
import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  group('Mobile attachment saves', () {
    const channel = MethodChannel('apollo/attachments');
    late Directory root;
    late MobileAttachmentStorage storage;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('apollo-mobile-');
      storage = MobileAttachmentStorage(channel, () async => root);
    });

    tearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      await root.delete(recursive: true);
    });

    test(
      'should discard the staged photo when library access is denied',
      () async {
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method != 'savePhoto') return true;
          throw PlatformException(code: 'permission_denied');
        });

        await expectLater(
          storage.save('Café.PNG', 'IMAGE/PNG', Uint8List.fromList([137, 80])),
          throwsA(
            isA<AttachmentSaveDenied>().having(
              (error) => error.photo,
              'photo',
              isTrue,
            ),
          ),
        );
        expect(await root.list().toList(), isEmpty);
      },
    );

    test(
      'should keep a cached video when the Downloads prompt is cancelled',
      () async {
        const video = ChatAttachment(
          id: '0123456789abcdef0123456789abcdef',
          name: 'clip.mov',
          mimeType: 'video/quicktime',
          sizeBytes: 3,
        );
        final cached = await File.fromUri(root.uri.resolve('cached.mov'))
            .writeAsBytes([1, 2, 3]);
        messenger.setMockMethodCallHandler(
          channel,
          (call) async => call.method != 'saveDownload',
        );

        expect(await storage.saveVideo(video, cached), isFalse);
        expect(await cached.readAsBytes(), [1, 2, 3]);
      },
    );
  });

  group('Desktop attachment downloads', () {
    late Directory root;
    late Directory downloads;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('apollo-downloads-');
      downloads = Directory.fromUri(root.uri.resolve('Downloads/'));
    });

    tearDown(() async {
      await root.delete(recursive: true);
    });

    Future<bool> save(Directory? folder, String name, List<int> bytes) {
      final files = NativeAttachmentFiles(
        FilePickerPlatform.instance,
        camera: ImagePicker(),
        clock: const SystemChatClock(),
        clearTemporaryFiles: false,
        storage: DesktopDownloads(() async => folder),
        screenshot: null,
      );
      return files.save(
        name: name,
        mimeType: 'application/octet-stream',
        bytes: Uint8List.fromList(bytes),
      );
    }

    test('should preserve the original filename and binary contents', () async {
      const name = 'Résumé #1 100% + 资料.zip';
      const bytes = [80, 75, 0, 255];

      expect(await save(downloads, name, bytes), isTrue);

      final file = File('${downloads.path}${Platform.pathSeparator}$name');
      expect(await file.readAsBytes(), bytes);
    });

    test('should keep existing and simultaneous downloads intact', () async {
      await downloads.create();
      final original = File.fromUri(downloads.uri.resolve('data.csv'));
      await original.writeAsBytes([1]);

      await Future.wait([
        save(downloads, 'data.csv', [2]),
        save(downloads, 'data.csv', [3]),
      ]);

      expect(await original.readAsBytes(), [1]);
      final first = File.fromUri(downloads.uri.resolve('data (1).csv'));
      final second = File.fromUri(downloads.uri.resolve('data (2).csv'));
      expect(
        [await first.readAsBytes(), await second.readAsBytes()],
        unorderedEquals([
          [2],
          [3],
        ]),
      );
    });

    test(
      'should save cached movies without replacing another download',
      () async {
        const movie = ChatAttachment(
          id: '0123456789abcdef0123456789abcdef',
          name: 'clip.mov',
          mimeType: 'video/quicktime',
          sizeBytes: 3,
        );
        final source = await File.fromUri(root.uri.resolve('movie'))
            .writeAsBytes([1, 2, 3]);
        final files = NativeAttachmentFiles(
          FilePickerPlatform.instance,
          camera: ImagePicker(),
          clock: const SystemChatClock(),
          clearTemporaryFiles: false,
          storage: DesktopDownloads(() async => downloads),
          screenshot: null,
        );
        await save(downloads, movie.name, [4]);
        await files.saveVideo(movie, source);
        expect(
          await File.fromUri(downloads.uri.resolve('clip (1).mov'))
              .readAsBytes(),
          [1, 2, 3],
        );
        expect(
          await File.fromUri(downloads.uri.resolve('clip.mov')).readAsBytes(),
          [4],
        );
      },
    );

    test('should reject filenames outside Downloads', () async {
      await expectLater(
        save(downloads, '../outside', [1]),
        throwsA(isA<FileSystemException>()),
      );
      expect(await root.list().toList(), isEmpty);
    });

    test('should report an unavailable Downloads folder', () async {
      await expectLater(
        save(null, 'report.pdf', [1]),
        throwsA(isA<FileSystemException>()),
      );
    });
  });
}
