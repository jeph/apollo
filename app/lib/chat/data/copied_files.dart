import 'dart:io';

import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:flutter/services.dart';

typedef CopiedFiles = ({List<AttachmentInput> files, AttachmentSource source});

/// What a paste would attach. Null when that is text or nothing.
Future<CopiedFiles?> readCopiedFiles(MethodChannel channel) async =>
    switch (await channel.invokeMethod<Object?>('files')) {
      final Uint8List picture => (
        files: [
          (
            name: 'image.png',
            length: () async => picture.length,
            readAsBytes: () async => picture,
          ),
        ],
        source: AttachmentSource.photos,
      ),
      final List<Object?> files => (
        files: files.map(_decode).toList(),
        source: AttachmentSource.files,
      ),
      _ => null,
    };

AttachmentInput _decode(Object? copied) {
  final {'path': path as String, 'folder': isFolder as bool} = copied! as Map;
  final file = File(path);
  return (
    name: file.uri.pathSegments.last,
    length: () async {
      if (isFolder) {
        throw const AttachmentSelectionException(foldersNotAttachable);
      }
      return await file.length();
    },
    readAsBytes: file.readAsBytes,
  );
}
