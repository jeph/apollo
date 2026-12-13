import 'dart:typed_data';

import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:file_picker/file_picker.dart';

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
      return await readAttachments(
        files.map(
          (file) => (
            name: file.name,
            length: file.length,
            readAsBytes: file.readAsBytes,
          ),
        ),
        existing,
      );
    } finally {
      if (clearTemporaryFiles) await _picker.clearTemporaryFiles();
    }
  }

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
