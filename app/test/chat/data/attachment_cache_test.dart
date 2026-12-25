import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:apollo/chat/data/file_attachment_store.dart';
import 'package:apollo/chat/domain/attachment_cache.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/chat_fakes.dart';

const _photo = ChatAttachment(
  id: '0123456789abcdef0123456789abcdef',
  name: 'café.jpg',
  mimeType: 'image/jpeg',
  sizeBytes: 3,
  inlineImage: true,
);
const _clip = ChatAttachment(
  id: '6789456789abcdef0123456789abcdef',
  name: 'clip.mov',
  mimeType: 'video/quicktime',
  sizeBytes: 3,
);
const _note = ChatAttachment(
  id: '123456789abcdef0123456789abcdef0',
  name: 'note.txt',
  mimeType: 'text/plain',
  sizeBytes: 2,
);
const _memo = ChatAttachment(
  id: '23456789abcdef0123456789abcdef01',
  name: 'voice-123.m4a',
  mimeType: voiceMemoMimeType,
  sizeBytes: 2,
);

Future<String> _sha256(List<int> bytes) async =>
    sha256.convert(bytes).toString();

void main() {
  group('AttachmentCache', () {
    final image = Uint8List.fromList([0, 255, 128]);
    final note = Uint8List.fromList([65, 66]);
    final audio = Uint8List.fromList([7, 9]);
    late FakeChatGatewayClient gateway;
    late Directory root;
    late FixedChatClock clock;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('apollo-attachment-cache-');
      clock = FixedChatClock();
      gateway = FakeChatGatewayClient()
        ..downloads[_photo.id] = image
        ..downloads[_note.id] = note
        ..downloads[_memo.id] = audio;
    });

    tearDown(() async {
      await gateway.dispose();
      await root.delete(recursive: true);
    });

    FileAttachmentStore store() => FileAttachmentStore(
      cacheDirectory: () async => root,
      now: clock.now,
      diskLimit: 5,
    );

    AttachmentCache open() => AttachmentCache(
      sha256: _sha256,
      download: gateway.downloadAttachment,
      store: store(),
      memoryLimit: 2,
    );

    final offline = throwsA(isA<ChatGatewayUnavailableException>());

    test(
      'should reuse immutable bytes and evict the coldest memory entry',
      () async {
        final cache = AttachmentCache(
          sha256: _sha256,
          download: gateway.downloadAttachment,
          memoryLimit: 5,
        );
        final first = await cache.load(_photo);
        await cache.load(_note);
        await cache.load(_photo);
        await cache.load(_memo);
        gateway.downloads.clear();

        expect(await cache.load(_photo), same(first));
        expect(() => first[0] = 4, throwsUnsupportedError);
        expect(await cache.load(_memo), audio);
        await expectLater(cache.load(_note), offline);
      },
    );

    test(
      'should share concurrent failures and allow a fresh download',
      () async {
        var downloads = 0;
        final cache = AttachmentCache(
          sha256: _sha256,
          download: (_, {required offset, required write}) async {
            downloads++;
            if (downloads == 1) {
              throw const ChatGatewayUnavailableException('Offline');
            }
            await write(image);
            return await _sha256(image);
          },
        );
        await Future.wait([
          expectLater(cache.load(_photo), offline),
          expectLater(cache.load(_photo), offline),
        ]);
        final results = await Future.wait([
          cache.load(_photo),
          cache.load(_photo),
        ]);

        expect(results, [image, image]);
        expect(downloads, 2);
      },
    );

    test(
      'should reopen concurrent downloads offline after a restart',
      () async {
        final cache = open();
        await Future.wait([cache.load(_photo), cache.load(_note)]);
        gateway.downloads.clear();

        final restarted = open();
        expect(await restarted.load(_photo), image);
        expect(await restarted.load(_note), note);
      },
    );

    test(
      'should promote memory hits on disk and evict by bytes after restart',
      () async {
        final cache = open();
        await cache.load(_note);
        await cache.load(_photo);
        await cache.load(_note);
        await cache.load(_memo);
        gateway.downloads.clear();

        final restarted = open();
        expect(await restarted.load(_note), note);
        expect(await restarted.load(_memo), audio);
        await expectLater(restarted.load(_photo), offline);
      },
    );

    test(
      'should honor disk reads when rebuilding the eviction order',
      () async {
        await open().load(_photo);
        clock.advance(const Duration(seconds: 1));
        await open().load(_note);
        clock.advance(const Duration(seconds: 1));
        final cache = open();
        await cache.load(_photo);
        await cache.load(_memo);
        gateway.downloads.clear();

        final restarted = open();
        expect(await restarted.load(_photo), image);
        expect(await restarted.load(_memo), audio);
        await expectLater(restarted.load(_note), offline);
      },
    );

    test(
      'should replace a truncated file and tolerate OS cache eviction',
      () async {
        final cache = open();
        await cache.load(_photo);
        final files = await root.list(recursive: true).toList();
        final file = files.whereType<File>().single;
        await file.writeAsBytes([0]);
        expect(await cache.load(_photo), image);
        await file.delete();
        expect(await cache.load(_photo), image);
        gateway.downloads.clear();
        expect(await open().load(_photo), image);
      },
    );

    test(
      'should still download and reuse bytes when storage is unavailable',
      () async {
        final cache = AttachmentCache(
          sha256: _sha256,
          download: gateway.downloadAttachment,
          store: FileAttachmentStore(
            cacheDirectory: () async => throw const FileSystemException(),
            now: clock.now,
          ),
        );
        expect(await cache.load(_note), note);
        gateway.downloads.clear();
        expect(await cache.load(_note), note);
      },
    );

    test(
      'should reuse a complete video offline and report chunk progress',
      () async {
        final disk = store();
        final progress = <double>[];
        final video = await disk.video(_clip, (
          _, {
          required offset,
          required write,
        }) async {
          await write(Uint8List.fromList([0]));
          await write(Uint8List.fromList([255, 128]));
          return await _sha256(image);
        }, progress.add);
        expect(progress, [1 / 3, 1]);
        expect(await video.readAsBytes(), image);
        final cached = await store().video(
          _clip,
          (_, {required offset, required write}) => throw StateError('Offline'),
          progress.add,
        );
        expect(await cached.readAsBytes(), image);
      },
    );

    test('should reject a transfer after unpairing', () async {
      final disk = store();
      final started = Completer<void>();
      final resume = Completer<void>();
      final transfer = disk.video(_clip, (
        _, {
        required offset,
        required write,
      }) async {
        await write(Uint8List.fromList([1]));
        started.complete();
        await resume.future;
        await write(Uint8List.fromList([2, 3]));
        return await _sha256([1, 2, 3]);
      }, (_) {});
      await started.future;
      await disk.clear();
      final current = await disk.video(_clip, (
        _, {
        required offset,
        required write,
      }) async {
        await write(image);
        return await _sha256(image);
      }, (_) {});
      resume.complete();
      await expectLater(
        transfer,
        throwsA(isA<ChatAttachmentUnavailableException>()),
      );
      expect(await current.readAsBytes(), image);
    });

    AttachmentDownload interruptedAfter(List<int> bytes) =>
        (_, {required offset, required write}) async {
          await write(Uint8List.fromList(bytes));
          throw const ChatGatewayUnavailableException('Dropped');
        };

    AttachmentDownload finishingWith(List<int> bytes, List<int> offsets) =>
        (_, {required offset, required write}) async {
          offsets.add(offset);
          await write(Uint8List.fromList(bytes));
          return await _sha256(image);
        };

    test('should continue a file where it stopped before a restart', () async {
      final offsets = <int>[];
      await expectLater(
        store().load(_photo, interruptedAfter([0, 255])),
        offline,
      );

      final resumed = await store().load(_photo, finishingWith([128], offsets));

      expect(offsets, [2]);
      expect(resumed, image);
      gateway.downloads.clear();
      expect(await open().load(_photo), image);
    });

    test('should continue a video where it stopped before a restart', () async {
      final offsets = <int>[];
      final progress = <double>[];
      await expectLater(
        store().video(_clip, interruptedAfter([0, 255]), (_) {}),
        offline,
      );

      final resumed = await store().video(
        _clip,
        finishingWith([128], offsets),
        progress.add,
      );

      expect(offsets, [2]);
      expect(progress, [2 / 3, 1]);
      expect(await resumed.readAsBytes(), image);
    });

    test('should download again when a saved part has the right size but '
        'the wrong bytes', () async {
      final offsets = <int>[];
      await expectLater(
        store().load(_photo, interruptedAfter([0, 0])),
        offline,
      );

      final file = await store().load(_photo, (
        _, {
        required offset,
        required write,
      }) async {
        offsets.add(offset);
        await write(Uint8List.sublistView(image, offset));
        return await _sha256(image);
      });

      expect(offsets, [2, 0]);
      expect(file, image);
    });

    test(
      'should fetch only the end of a complete but unchecked file',
      () async {
        final offsets = <int>[];
        await expectLater(
          store().load(_photo, interruptedAfter(image)),
          offline,
        );

        final file = await store().load(_photo, finishingWith([128], offsets));

        expect(offsets, [2]);
        expect(file, image);
      },
    );

    test('should refuse a file that never matches its checksum', () async {
      final offsets = <int>[];

      await expectLater(
        store().load(_photo, finishingWith([1, 2, 3], offsets)),
        throwsA(isA<ChatAttachmentUnavailableException>()),
      );
      await expectLater(
        AttachmentCache(
          sha256: _sha256,
          download: finishingWith([1, 2, 3], offsets),
        ).load(_photo),
        throwsA(isA<ChatAttachmentUnavailableException>()),
      );

      expect(offsets, List.filled(maxDamagedDownloads + 1, 0));
      expect(
        await root.list(recursive: true).where((e) => e is File).isEmpty,
        isTrue,
      );
    });

    test('should drop the partial file once Hermes deleted it', () async {
      final offsets = <int>[];
      await expectLater(
        store().load(_photo, interruptedAfter([0, 255])),
        offline,
      );
      await expectLater(
        store().load(
          _photo,
          (_, {required offset, required write}) =>
              throw const ChatAttachmentUnavailableException('Deleted'),
        ),
        throwsA(isA<ChatAttachmentUnavailableException>()),
      );

      await store().load(_photo, finishingWith(image, offsets));

      expect(offsets, [0]);
    });

    test('should evict an abandoned partial file to make room', () async {
      final offsets = <int>[];
      await expectLater(
        store().load(_photo, interruptedAfter([0, 255])),
        offline,
      );
      final cache = open();
      await cache.load(_note);
      await cache.load(_memo);

      await store().load(_photo, finishingWith(image, offsets));

      expect(offsets, [0]);
    });

    test('should never evict a file while it downloads', () async {
      final disk = store();
      final started = Completer<void>();
      final resume = Completer<void>();
      final transfer = disk.load(_photo, (
        _, {
        required offset,
        required write,
      }) async {
        await write(Uint8List.fromList([0, 255]));
        started.complete();
        await resume.future;
        await write(Uint8List.fromList([128]));
        return await _sha256(image);
      });
      await started.future;
      await disk.load(_note, gateway.downloadAttachment);
      await disk.load(_memo, gateway.downloadAttachment);
      resume.complete();

      expect(await transfer, image);
      gateway.downloads.clear();
      expect(await open().load(_photo), image);
    });

    test(
      'should start over in memory when the system reclaims a partial file',
      () async {
        final offsets = <int>[];
        final cache = AttachmentCache(
          sha256: _sha256,
          store: store(),
          download: (_, {required offset, required write}) async {
            offsets.add(offset);
            await write(Uint8List.sublistView(image, offset, 2));
            if (offsets.length == 1) {
              final files = await root.list(recursive: true).toList();
              await files.whereType<File>().single.delete();
            }
            await write(Uint8List.sublistView(image, 2));
            return await _sha256(image);
          },
        );

        expect(await cache.load(_photo), image);
        expect(offsets, [0, 0]);
      },
    );

    test('should share video progress between save and preview', () async {
      final disk = store();
      final progress = <double>[];
      final first = disk.video(_clip, (
        _, {
        required offset,
        required write,
      }) async {
        await write(image);
        return await _sha256(image);
      }, (_) {});
      final second = disk.video(
        _clip,
        (_, {required offset, required write}) =>
            throw StateError('Already downloading'),
        progress.add,
      );
      expect(await second, await first);
      expect(progress, [1.0]);
    });

    test('should erase both tiers without removing unrelated files', () async {
      final other = await File.fromUri(root.uri.resolve('other'))
          .writeAsBytes(audio);
      final stack = TestChatStack.create(attachmentStore: store());
      addTearDown(stack.dispose);
      stack.gatewayClient.downloads[_photo.id] = image;
      await stack.controller.downloadAttachment(_photo);
      stack.gatewayClient.downloads.clear();
      gateway.downloads.clear();

      await stack.controller.clearLocalData();

      await expectLater(stack.controller.downloadAttachment(_photo), offline);
      await expectLater(open().load(_photo), offline);
      expect(await other.readAsBytes(), audio);
    });

    test(
      'should discard a late download without overwriting a new pairing',
      () async {
        final started = Completer<void>();
        final pending = Completer<Uint8List>();
        final replacement = Uint8List.fromList([1, 2, 3]);
        final cache = AttachmentCache(
          sha256: _sha256,
          store: store(),
          download: (_, {required offset, required write}) async {
            if (started.isCompleted) {
              await write(replacement);
              return await _sha256(replacement);
            }
            started.complete();
            await write(await pending.future);
            return await _sha256(image);
          },
        );
        final old = cache.load(_photo);
        await started.future;
        await cache.clear();
        await cache.load(_photo);
        pending.complete(image);

        await expectLater(
          old,
          throwsA(isA<ChatAttachmentUnavailableException>()),
        );
        expect(await cache.load(_photo), replacement);
        expect(await open().load(_photo), replacement);
      },
    );
  });
}
