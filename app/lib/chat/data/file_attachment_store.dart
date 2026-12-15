import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:apollo/chat/domain/attachment_cache.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:path_provider/path_provider.dart'
    show MissingPlatformDirectoryException;

typedef AttachmentDownload = Future<void> Function(
  ChatAttachment file,
  Future<void> Function(Uint8List) write,
);

typedef _VideoTransfer = ({
  Future<File> result,
  List<void Function(double)> listeners,
});

final class FileAttachmentStore implements AttachmentStore {
  new({
    required this._cacheDirectory,
    required this._clock,
    this._diskLimit = 500 * 1000 * 1000,
  });

  final Future<Directory> Function() _cacheDirectory;
  final ChatClock _clock;
  final int _diskLimit;
  Directory? _directory;
  Future<void> _tail = Future<void>.value();
  Map<String, int> _sizes = {};
  int _total = 0;
  bool _indexed = false;
  int _lastAccess = 0;
  var _generation = 0;
  final _pending = <ChatAttachment, _VideoTransfer>{};
  var _cleanedStaging = false;
  final _posters = <ChatAttachment, Uint8List>{};

  Uint8List? poster(ChatAttachment file) => _posters[file];

  void rememberPoster(ChatAttachment file, Uint8List image) {
    _posters.remove(file);
    if (_posters.length >= 16) _posters.remove(_posters.keys.first);
    _posters[file] = image;
  }

  Future<T> _serialized<T>(Future<T> Function(Directory) operation) async {
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    await previous;
    try {
      final directory = _directory ??= Directory.fromUri(
        (await _cacheDirectory()).uri.resolve('attachments/'),
      );
      return await operation(directory);
    } on MissingPlatformDirectoryException {
      throw const FileSystemException('Cache directory unavailable');
    } on PlatformException {
      throw const FileSystemException('Cache directory unavailable');
    } finally {
      done.complete();
    }
  }

  @override
  Future<Uint8List?> read(ChatAttachment file) async {
    try {
      return await _serialized((directory) async {
        final entry = File.fromUri(directory.uri.resolve(file.id));
        if (await entry.length() != file.sizeBytes) return null;
        final bytes = await entry.readAsBytes();
        await _touch(entry);
        return bytes;
      });
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<void> touch(ChatAttachment file) async {
    if (_directory == null) return;
    await _serialized(
      (directory) => _touch(File.fromUri(directory.uri.resolve(file.id))),
    );
  }

  Future<void> _touch(File entry) async {
    final size = _sizes.remove(entry.path);
    if (size != null) _sizes[entry.path] = size;
    final now = _clock.now().millisecondsSinceEpoch;
    _lastAccess = now > _lastAccess ? now : _lastAccess + 1;
    try {
      await entry.setLastModified(
        DateTime.fromMillisecondsSinceEpoch(_lastAccess),
      );
    } on FileSystemException {
      return;
    }
  }

  @override
  Future<void> write(ChatAttachment file, Uint8List bytes) async {
    if (bytes.length > _diskLimit) return;
    try {
      await _serialized((directory) async {
        await directory.create(recursive: true);
        final entry = File.fromUri(directory.uri.resolve(file.id));
        final partial = File.fromUri(directory.uri.resolve('download.part'));
        await partial.writeAsBytes(bytes);
        await _publish(directory, entry, partial, bytes.length);
      });
    } on FileSystemException {
      _indexed = false;
    }
  }

  Future<void> _publish(
    Directory directory,
    File entry,
    File partial,
    int length,
  ) async {
    if (!_indexed) {
      _sizes = await _index(directory);
      _total = _sizes.values.fold(0, (sum, size) => sum + size);
      _indexed = true;
    }
    try {
      await _makeRoom(entry, length);
      await partial.rename(entry.path);
    } on FileSystemException {
      _indexed = false;
      rethrow;
    }
    _sizes[entry.path] = length;
    _total += length;
    await _touch(entry);
  }

  Future<File> video(
    ChatAttachment file,
    AttachmentDownload download,
    void Function(double) progress,
  ) {
    if (!file.isValid || file.sizeBytes > _diskLimit) {
      throw const ChatAttachmentUnavailableException('Invalid video.');
    }
    final transfer = _pending.putIfAbsent(file, () {
      final generation = _generation;
      final listeners = <void Function(double)>[];
      void update(double value) {
        for (final listener in listeners) {
          listener(value);
        }
      }

      final result = _video(file, download, update, generation).whenComplete(
        () {
          if (_generation == generation) _pending.remove(file);
        },
      );
      return (result: result, listeners: listeners);
    });
    transfer.listeners.add(progress);
    return transfer.result;
  }

  Future<File> _video(
    ChatAttachment file,
    AttachmentDownload download,
    void Function(double) progress,
    int generation,
  ) async {
    final ext =
        file.mimeType == 'video/quicktime' ||
            file.name.toLowerCase().endsWith('.mov')
        ? 'mov'
        : 'mp4';
    void checkGeneration() {
      if (_generation != generation) {
        throw const ChatAttachmentUnavailableException('Attachment cleared.');
      }
    }

    final (target, staging) = await _serialized((directory) async {
      checkGeneration();
      await directory.create(recursive: true);
      if (!_cleanedStaging) {
        await _discardStaging(directory);
        _cleanedStaging = true;
      }
      final target = File.fromUri(directory.uri.resolve('${file.id}.$ext'));
      try {
        if (await target.length() == file.sizeBytes) {
          await _touch(target);
          return (target, null);
        }
      } on PathNotFoundException {
        // Cache miss.
      }
      return (target, await directory.createTemp('video-'));
    });
    if (staging == null) return target;
    final entry = File.fromUri(staging.uri.resolve('download.part'));
    var received = 0;
    try {
      checkGeneration();
      final writer = await entry.open(mode: FileMode.write);
      try {
        await download(file, (bytes) async {
          checkGeneration();
          await writer.writeFrom(bytes);
          received += bytes.length;
          progress(received / file.sizeBytes);
        });
      } finally {
        await writer.close();
      }
      if (received != file.sizeBytes) {
        throw const ChatAttachmentUnavailableException('Incomplete video.');
      }
      return await _serialized((directory) async {
        checkGeneration();
        await _publish(directory, target, entry, received);
        return target;
      });
    } finally {
      try {
        await staging.delete(recursive: true);
      } on PathNotFoundException {
        // Clearing the attachment cache also removes in-flight files.
      }
    }
  }

  static Future<void> _discardStaging(Directory directory) async {
    await for (final entry in directory.list(followLinks: false)) {
      if (entry is Directory &&
          entry.uri.toString().startsWith(
            directory.uri.resolve('video-').toString(),
          )) {
        await entry.delete(recursive: true);
      }
    }
  }

  static Future<Map<String, int>> _index(Directory directory) =>
      Isolate.run(() {
        final entries = <({String path, FileStat stat})>[];
        for (final entry in directory.listSync(followLinks: false)) {
          if (entry is! File || entry.path.endsWith('.part')) continue;
          final stat = entry.statSync();
          if (stat.type == FileSystemEntityType.file) {
            entries.add((path: entry.path, stat: stat));
          }
        }
        entries.sort((a, b) => a.stat.modified.compareTo(b.stat.modified));
        return {for (final entry in entries) entry.path: entry.stat.size};
      });

  Future<void> _makeRoom(File entry, int length) async {
    _total -= _sizes.remove(entry.path) ?? 0;
    while (_total + length > _diskLimit) {
      final oldest = _sizes.keys.first;
      _total -= _sizes.remove(oldest)!;
      try {
        await File(oldest).delete();
      } on PathNotFoundException {
        continue;
      }
    }
  }

  @override
  Future<void> clear() {
    _generation++;
    _pending.clear();
    _posters.clear();
    return _serialized((directory) async {
      _sizes.clear();
      _total = 0;
      _indexed = false;
      try {
        await directory.delete(recursive: true);
      } on PathNotFoundException {
        return;
      }
    });
  }
}
