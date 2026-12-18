import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/chat/domain/shared_content.dart';
import 'package:flutter/services.dart';

final class MethodChannelSharedContentReceiver
    implements SharedContentReceiver {
  new(this._channel, {required this.publishDestinations}) {
    _channel.setMethodCallHandler(_handleCall);
    _contents.onListen = () => unawaited(_ready());
  }

  final MethodChannel _channel;
  final bool publishDestinations;
  final _contents = StreamController<SharedContent>.broadcast(sync: true);

  @override
  Stream<SharedContent> get sharedContent => _contents.stream;

  Future<void> _ready() async {
    try {
      await _channel.invokeMethod<void>('ready', {
        'maxBytes': maxAttachmentBytes,
        'maxCount': maxAttachmentCount,
      });
    } on PlatformException {
      if (_contents.hasListener) {
        _contents.addError(
          const SharedContentException('Couldn’t open shared items.'),
        );
      }
    }
  }

  @override
  Future<void> clear() async {
    if (publishDestinations) await _channel.invokeMethod<void>('clear');
  }

  @override
  Future<void> publish(List<ShareDestination> destinations) async {
    if (!publishDestinations) return;
    try {
      await _channel.invokeMethod<void>('destinations', [
        for (final item in destinations)
          {
            'id': item.id,
            'title': item.title,
            'preview': item.preview,
            'draft': item.draft,
          },
      ]);
    } on PlatformException {
      if (_contents.hasListener) {
        _contents.addError(
          const SharedContentException('Couldn’t update share destinations.'),
        );
      }
    }
  }

  Future<bool> _handleCall(MethodCall call) async {
    if (call.method != 'shared') throw MissingPluginException();
    if (!_contents.hasListener) return false;
    try {
      final content = await _decode(call.arguments);
      if (!_contents.hasListener) return false;
      if (!content.isEmpty) _contents.add(content);
    } on SharedContentException catch (error, stackTrace) {
      if (!_contents.hasListener) return false;
      _contents.addError(error, stackTrace);
    } on FileSystemException catch (_, stackTrace) {
      if (!_contents.hasListener) return false;
      _contents.addError(
        const SharedContentException(
          'Couldn’t read this file. Share it again.',
        ),
        stackTrace,
      );
    }
    return true;
  }

  Future<SharedContent> _decode(Object? arguments) async {
    if (arguments is! Map) {
      throw const SharedContentException('Shared content payload is invalid.');
    }
    final fields = arguments.cast<Object?, Object?>();
    if (fields['error'] case final String message) {
      throw SharedContentException(message);
    }
    final id = fields['conversationId'];
    final question = fields['question'];
    if ((id != null && (id is! String || !isValidConversationId(id))) ||
        (question != null && question is! String)) {
      throw const SharedContentException(
        'Invalid share destination or question.',
      );
    }
    final text = fields['text'];
    if (text != null && text is! String) {
      throw const SharedContentException('Shared text must be a string.');
    }
    final rawFiles = fields['files'];
    if (rawFiles is! List) {
      throw const SharedContentException('Shared files must be a list.');
    }
    if (rawFiles.length > maxAttachmentCount) {
      throw const SharedContentException(tooManyAttachments);
    }

    var totalBytes = 0;
    final attachments = <OutgoingAttachment>[];
    for (final rawFile in rawFiles) {
      if (rawFile is! Map) {
        throw const SharedContentException('A shared file entry is invalid.');
      }
      final fields = rawFile.cast<Object?, Object?>();
      final path = fields['path'];
      final name = fields['name'];
      final mimeType = fields['mimeType'];
      if (path is! String || !File(path).isAbsolute) {
        throw const SharedContentException(
          'A shared file must have an absolute path.',
        );
      }
      if (name is! String || !isSafeAttachmentName(name)) {
        throw const SharedContentException('A shared file name is invalid.');
      }
      if (mimeType is! String || !isValidAttachmentMimeType(mimeType)) {
        throw const SharedContentException(
          'A shared file MIME type is invalid.',
        );
      }
      final file = File(path);
      final size = await file.length();
      if (size > maxAttachmentBytes - totalBytes) {
        throw const SharedContentException(attachmentsTooLarge);
      }
      final bytes = await file.readAsBytes();
      if (bytes.length > maxAttachmentBytes - totalBytes) {
        throw const SharedContentException(attachmentsTooLarge);
      }
      totalBytes += bytes.length;
      attachments.add(
        OutgoingAttachment(
          name: name,
          mimeType: mimeType,
          bytes: bytes,
          inlineImage: mimeType.startsWith('image/'),
        ),
      );
    }
    var selection = (text as String?)?.trim();
    if (selection != null &&
        selection.length > maxOutgoingMessageTextBytes ~/ 4) {
      final bytes = utf8.encode(selection);
      if (bytes.length + totalBytes > maxAttachmentBytes) {
        throw const SharedContentException(attachmentsTooLarge);
      }
      attachments.add(
        OutgoingAttachment(
          name: 'Shared text.txt',
          mimeType: 'text/plain',
          bytes: bytes,
        ),
      );
      selection = null;
    }
    final error = outgoingAttachmentValidationError(attachments);
    if (error != null) throw SharedContentException(error);
    return SharedContent(
      text: selection == '' ? null : selection,
      question: question as String? ?? '',
      conversationId: id as String?,
      useCurrent: fields['useCurrent'] == true,
      attachments: attachments,
    );
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    unawaited(_contents.close());
  }
}
