import 'dart:typed_data';

import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:file_picker/file_picker.dart';
import 'package:mime/mime.dart';

final class NativeAttachmentFiles implements AttachmentFiles {
  const new(
    this._picker, {
    required this.clearTemporaryFiles,
    this.onPickerVisibility,
  });

  final bool clearTemporaryFiles;

  final FilePickerPlatform _picker;
  final Future<void> Function(bool)? onPickerVisibility;

  Future<T> _withPicker<T>(Future<T> Function() operation) async {
    await onPickerVisibility?.call(true);
    try {
      return await operation();
    } finally {
      await onPickerVisibility?.call(false);
    }
  }

  @override
  Future<List<OutgoingAttachment>> pick(
    AttachmentSource source,
    List<OutgoingAttachment> existing,
  ) async {
    final files = await _withPicker(
      () => _picker.pickFiles(
        type: source == AttachmentSource.photos ? FileType.image : FileType.any,
        darwinOptions: const DarwinOptions(
          assetRepresentationMode: DarwinAssetRepresentationMode.compatible,
        ),
      ),
    );
    if (files.isEmpty) return const [];
    try {
      if (files.length + existing.length > maxAttachmentCount) {
        throw const AttachmentSelectionException(tooManyAttachments);
      }
      var remaining = maxAttachmentBytes;
      for (final file in existing) {
        remaining -= file.bytes.length;
      }
      final result = <OutgoingAttachment>[];
      for (final file in files) {
        final size = await file.length();
        if (size != null && size > remaining) throw _tooLarge;
        final bytes = await file.readAsBytes();
        if (bytes.length > remaining) throw _tooLarge;
        remaining -= bytes.length;
        final mime = lookupMimeType(file.name, headerBytes: bytes);
        result.add(
          OutgoingAttachment(
            name: file.name,
            mimeType: mime != null && isValidAttachmentMimeType(mime)
                ? mime
                : 'application/octet-stream',
            bytes: bytes,
          ),
        );
      }
      final error = outgoingAttachmentValidationError([...existing, ...result]);
      if (error != null) throw AttachmentSelectionException(error);
      return result;
    } finally {
      if (clearTemporaryFiles) await _picker.clearTemporaryFiles();
    }
  }

  static const _tooLarge = AttachmentSelectionException(attachmentsTooLarge);

  @override
  Future<bool> save({
    required String name,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    final destination = await _withPicker(
      () => _picker.saveFile(fileName: name, mimeType: mimeType, bytes: bytes),
    );
    return destination != null;
  }
}
