import 'dart:convert';
import 'dart:io';

import 'package:apollo/chat/data/shared_content_receiver.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  const codec = StandardMethodCodec();

  setUp(() {
    for (final name in [
      'apollo/share-test',
      'apollo/share-invalid-name',
      'apollo/share-too-large',
    ]) {
      messenger.setMockMethodCallHandler(
        MethodChannel(name),
        (call) async => null,
      );
    }
  });
  group('Share delivery', () {
    const channel = MethodChannel('apollo/share-test');
    test(
      'should keep a large Unicode selection intact as a text file',
      () async {
        final receiver = MethodChannelSharedContentReceiver(
          channel,
          publishDestinations: false,
        );
        addTearDown(receiver.dispose);
        final value = receiver.sharedContent.first;
        final text = '日é' * 100000;
        await messenger.handlePlatformMessage(
          channel.name,
          codec.encodeMethodCall(
            MethodCall('shared', {'text': text, 'files': const <Object>[]}),
          ),
          null,
        );
        final item = await value;
        expect(item.text, isNull);
        expect(utf8.decode(item.attachments.single.bytes), text);
      },
    );
    test(
      'should leave an early share with the host until the shell listens',
      () async {
        final receiver = MethodChannelSharedContentReceiver(
          channel,
          publishDestinations: false,
        );
        addTearDown(receiver.dispose);
        await messenger.handlePlatformMessage(
          channel.name,
          codec.encodeMethodCall(
            const MethodCall('shared', {'text': 'x', 'files': <Object>[]}),
          ),
          (bytes) => expect(codec.decodeEnvelope(bytes!), isFalse),
        );
      },
    );
  });
  test(
    'should convert text and shared files into outgoing attachments',
    () async {
      final root = await Directory.systemTemp.createTemp('apollo-share-');
      addTearDown(() => root.delete(recursive: true));
      final path = '${root.path}/note.txt';
      await File(path).writeAsBytes([1, 2, 3]);
      const channel = MethodChannel('apollo/share-test');
      final receiver = MethodChannelSharedContentReceiver(
        channel,
        publishDestinations: false,
      );
      addTearDown(receiver.dispose);

      final content = receiver.sharedContent.first;
      await messenger.handlePlatformMessage(
        channel.name,
        codec.encodeMethodCall(
          MethodCall('shared', {
            'text': 'hello',
            'files': [
              {'path': path, 'name': 'note.txt', 'mimeType': 'text/plain'},
            ],
          }),
        ),
        (_) {},
      );

      final value = await content;
      expect(value.text, 'hello');
      expect(value.attachments, hasLength(1));
      expect(
        value.attachments.single,
        OutgoingAttachment(
          name: 'note.txt',
          mimeType: 'text/plain',
          bytes: Uint8List.fromList([1, 2, 3]),
        ),
      );
    },
  );

  test('should report an invalid shared file name', () async {
    final root = await Directory.systemTemp.createTemp('apollo-share-');
    addTearDown(() => root.delete(recursive: true));
    final path = '${root.path}/note.txt';
    await File(path).writeAsBytes([1]);
    const channel = MethodChannel('apollo/share-invalid-name');
    final receiver = MethodChannelSharedContentReceiver(
      channel,
      publishDestinations: false,
    );
    addTearDown(receiver.dispose);

    final error = receiver.sharedContent.first.then<void>(
      (_) => fail('Expected shared content to fail'),
      onError: (Object error) {
        expect(error, isA<Exception>());
      },
    );
    await messenger.handlePlatformMessage(
      channel.name,
      codec.encodeMethodCall(
        MethodCall('shared', {
          'text': null,
          'files': [
            {'path': path, 'name': '../note.txt', 'mimeType': 'text/plain'},
          ],
        }),
      ),
      (_) {},
    );
    await error;
  });

  test('should reject a shared file above the size limit', () async {
    final root = await Directory.systemTemp.createTemp('apollo-share-');
    addTearDown(() => root.delete(recursive: true));
    final path = '${root.path}/large.bin';
    final file = await File(path).open(mode: FileMode.write);
    await file.setPosition(maxAttachmentBytes + 1);
    await file.writeByte(1);
    await file.close();
    const channel = MethodChannel('apollo/share-too-large');
    final receiver = MethodChannelSharedContentReceiver(
      channel,
      publishDestinations: false,
    );
    addTearDown(receiver.dispose);

    final error = receiver.sharedContent.first.then<void>(
      (_) => fail('Expected shared content to fail'),
      onError: (Object error) => expect(error.toString(), attachmentsTooLarge),
    );
    await messenger.handlePlatformMessage(
      channel.name,
      codec.encodeMethodCall(
        MethodCall('shared', {
          'text': '',
          'files': [
            {
              'path': path,
              'name': 'large.bin',
              'mimeType': 'application/octet-stream',
            },
          ],
        }),
      ),
      (_) {},
    );
    await error;
  });
}
