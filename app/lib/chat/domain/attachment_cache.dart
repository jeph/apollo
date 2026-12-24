import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';

typedef AttachmentDownload = Future<String> Function(
  ChatAttachment file, {
  required int offset,
  required Future<void> Function(Uint8List) write,
});

abstract interface class AttachmentStore {
  Future<Uint8List?> load(ChatAttachment file, AttachmentDownload download);
  Future<void> touch(ChatAttachment file);
  Future<void> clear();
}

typedef _PendingDownloads = Map<(String, int), Future<Uint8List>>;

final class AttachmentCache {
  new({
    required this._download,
    required this._sha256,
    this._store,
    this._memoryLimit = 32 * 1024 * 1024,
  });

  final AttachmentDownload _download;
  final Future<String> Function(Uint8List) _sha256;
  final AttachmentStore? _store;
  final int _memoryLimit;
  final _memory = <String, Uint8List>{};
  _PendingDownloads _pending = {};
  int _memoryBytes = 0;

  Future<Uint8List> load(ChatAttachment file) {
    if (!file.isValid) {
      return Future.error(
        const ChatAttachmentUnavailableException('Invalid attachment.'),
      );
    }
    final bytes = _memory[file.id];
    if (bytes != null && bytes.length == file.sizeBytes) {
      _memory.remove(file.id);
      _memory[file.id] = bytes;
      unawaited(_store?.touch(file));
      return Future.syncValue(bytes);
    }

    final pending = _pending;
    final key = (file.id, file.sizeBytes);
    return pending[key] ??= _load(file, pending).whenComplete(() {
      unawaited(pending.remove(key));
    });
  }

  Future<Uint8List> _load(
    ChatAttachment file,
    _PendingDownloads pending,
  ) async {
    final stored = await _store?.load(file, _download);
    _checkCurrent(pending);
    final bytes = (stored ?? await _downloadToMemory(file))
        .asUnmodifiableView();
    _checkCurrent(pending);
    if (bytes.length > _memoryLimit) return bytes;
    _memoryBytes -= _memory.remove(file.id)?.length ?? 0;
    while (_memoryBytes + bytes.length > _memoryLimit) {
      _memoryBytes -= _memory.remove(_memory.keys.first)!.length;
    }
    _memory[file.id] = bytes;
    _memoryBytes += bytes.length;
    return bytes;
  }

  Future<Uint8List> _downloadToMemory(ChatAttachment file) async {
    final bytes = Uint8List(file.sizeBytes);
    var received = 0;
    final expected = await _download(
      file,
      offset: 0,
      write: (chunk) async {
        bytes.setAll(received, chunk);
        received += chunk.length;
      },
    );
    if (received != file.sizeBytes || await _sha256(bytes) != expected) {
      throw const ChatAttachmentUnavailableException('Damaged attachment.');
    }
    return bytes;
  }

  void _checkCurrent(_PendingDownloads pending) {
    if (pending != _pending) {
      throw const ChatAttachmentUnavailableException('Attachment cleared.');
    }
  }

  Future<void> clear() async {
    _pending = {};
    _memory.clear();
    _memoryBytes = 0;
    await _store?.clear();
  }
}
