import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:apollo/chat/domain/attachment_cache.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/shared/crypto/background_sha256.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:path_provider/path_provider.dart'
    show MissingPlatformDirectoryException;

typedef _Transfer = ({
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
  final _transfers = <String, _Transfer>{};
  final _writing = <String>{};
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
  Future<Uint8List?> load(
    ChatAttachment file,
    AttachmentDownload download,
  ) async {
    if (file.sizeBytes > _diskLimit) return null;
    try {
      final entry = await _fetch(file, file.id, download, (_) {});
      return await _serialized((_) => entry.readAsBytes());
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

  Future<File> video(
    ChatAttachment file,
    AttachmentDownload download,
    void Function(double) progress,
  ) {
    if (!file.isValid || file.sizeBytes > _diskLimit) {
      throw const ChatAttachmentUnavailableException('Invalid video.');
    }
    final extension =
        file.mimeType == 'video/quicktime' ||
            file.name.toLowerCase().endsWith('.mov')
        ? 'mov'
        : 'mp4';
    return _fetch(file, '${file.id}.$extension', download, progress);
  }

  Future<File> _fetch(
    ChatAttachment file,
    String name,
    AttachmentDownload download,
    void Function(double) progress,
  ) {
    final transfer = _transfers.putIfAbsent(name, () {
      final generation = _generation;
      final listeners = <void Function(double)>[];
      void update(double value) {
        for (final listener in listeners) {
          listener(value);
        }
      }

      final result = _transfer(file, name, download, update, generation)
          .whenComplete(() {
            if (_generation == generation) _transfers.remove(name);
          });
      return (result: result, listeners: listeners);
    });
    transfer.listeners.add(progress);
    return transfer.result;
  }

  Future<File> _transfer(
    ChatAttachment file,
    String name,
    AttachmentDownload download,
    void Function(double) progress,
    int generation,
  ) async {
    final (target, partial) = await _serialized((directory) async {
      _checkGeneration(generation);
      await directory.create(recursive: true);
      final target = File.fromUri(directory.uri.resolve(name));
      if (await _lengthOf(target) == file.sizeBytes) {
        await _touch(target);
        return (target, null);
      }
      final partial = File.fromUri(directory.uri.resolve('$name.part'));
      await _reserve(directory, partial, file.sizeBytes);
      return (target, partial);
    });
    if (partial == null) return target;
    try {
      for (var damaged = 0; damaged < maxDamagedDownloads; damaged++) {
        final sha256 = await _receive(
          file,
          partial,
          download,
          progress,
          generation,
        );
        final published = await _publishIfIntact(
          target,
          partial,
          file.sizeBytes,
          sha256,
          generation,
        );
        if (published) return target;
      }
      throw const ChatAttachmentUnavailableException('Damaged attachment.');
    } on ChatAttachmentUnavailableException {
      if (_generation == generation) await _discard(partial);
      rethrow;
    } finally {
      if (_generation == generation) _writing.remove(partial.path);
    }
  }

  Future<bool> _publishIfIntact(
    File target,
    File partial,
    int length,
    String sha256,
    int generation,
  ) => _serialized((_) async {
    _checkGeneration(generation);
    final intact = await sha256OfFile(partial.path) == sha256;
    _checkGeneration(generation);
    if (!intact) {
      await partial.delete();
      return false;
    }
    await _publish(target, partial, length);
    return true;
  });

  Future<String> _receive(
    ChatAttachment file,
    File partial,
    AttachmentDownload download,
    void Function(double) progress,
    int generation,
  ) async {
    var received = await _lengthOf(partial) ?? 0;
    if (received > 0) progress(received / file.sizeBytes);
    final sha256 = await download(
      file,
      offset: received,
      write: (bytes) => _serialized((_) async {
        _checkGeneration(generation);
        if ((await _lengthOf(partial) ?? 0) != received) {
          throw FileSystemException('Partial file changed', partial.path);
        }
        final isLast = received + bytes.length == file.sizeBytes;
        await partial.writeAsBytes(bytes, mode: FileMode.append, flush: isLast);
        received += bytes.length;
        progress(received / file.sizeBytes);
      }),
    );
    if (received != file.sizeBytes) {
      throw const ChatAttachmentUnavailableException('Incomplete attachment.');
    }
    return sha256;
  }

  void _checkGeneration(int generation) {
    if (_generation != generation) {
      throw const ChatAttachmentUnavailableException('Attachment cleared.');
    }
  }

  Future<void> _reserve(Directory directory, File partial, int length) async {
    if (!_indexed) {
      _sizes = await _index(directory);
      _total = _sizes.values.fold(0, (sum, size) => sum + size);
      _indexed = true;
    }
    if ((await _lengthOf(partial) ?? 0) >= length) {
      await _truncate(partial, length - 1);
    }
    _forget(partial);
    await _makeRoom(length);
    _writing.add(partial.path);
    _sizes[partial.path] = length;
    _total += length;
  }

  Future<void> _publish(File target, File partial, int length) async {
    _forget(target);
    _forget(partial);
    try {
      await partial.rename(target.path);
    } on FileSystemException {
      _indexed = false;
      rethrow;
    }
    _sizes[target.path] = length;
    _total += length;
    await _touch(target);
  }

  Future<void> _discard(File partial) => _serialized((_) async {
    _forget(partial);
    await _deleteIfPresent(partial);
  });

  void _forget(File entry) => _total -= _sizes.remove(entry.path) ?? 0;

  static Future<void> _truncate(File entry, int length) async {
    final file = await entry.open(mode: FileMode.append);
    try {
      await file.truncate(length);
    } finally {
      await file.close();
    }
  }

  static Future<int?> _lengthOf(File entry) async {
    try {
      return await entry.length();
    } on PathNotFoundException {
      return null;
    }
  }

  static Future<void> _deleteIfPresent(File entry) async {
    try {
      await entry.delete();
    } on PathNotFoundException {
      return;
    }
  }

  static Future<Map<String, int>> _index(Directory directory) =>
      Isolate.run(() {
        final entries = <({String path, FileStat stat})>[];
        for (final entry in directory.listSync(followLinks: false)) {
          if (entry is! File) continue;
          final stat = entry.statSync();
          if (stat.type == FileSystemEntityType.file) {
            entries.add((path: entry.path, stat: stat));
          }
        }
        entries.sort((a, b) => a.stat.modified.compareTo(b.stat.modified));
        return {for (final entry in entries) entry.path: entry.stat.size};
      });

  Future<void> _makeRoom(int length) async {
    final coldest = _sizes.keys.where((path) => !_writing.contains(path));
    for (final path in coldest.toList()) {
      if (_total + length <= _diskLimit) return;
      final entry = File(path);
      await _deleteIfPresent(entry);
      _forget(entry);
    }
  }

  @override
  Future<void> clear() {
    _generation++;
    _transfers.clear();
    _writing.clear();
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
