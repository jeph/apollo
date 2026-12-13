import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:apollo/chat/domain/attachment_cache.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:path_provider/path_provider.dart'
    show MissingPlatformDirectoryException;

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
        if (!_indexed) {
          _sizes = await _index(directory, partial);
          _total = _sizes.values.fold(0, (sum, size) => sum + size);
          _indexed = true;
        }
        await _makeRoom(entry, bytes.length);
        await partial.writeAsBytes(bytes);
        await partial.rename(entry.path);
        _sizes[entry.path] = bytes.length;
        _total += bytes.length;
        await _touch(entry);
      });
    } on FileSystemException {
      _indexed = false;
    }
  }

  static Future<Map<String, int>> _index(Directory directory, File partial) =>
      Isolate.run(() {
        final entries = <({String path, FileStat stat})>[];
        for (final entry in directory.listSync(followLinks: false)) {
          if (entry is! File || entry.path == partial.path) continue;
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
  Future<void> clear() => _serialized((directory) async {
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
