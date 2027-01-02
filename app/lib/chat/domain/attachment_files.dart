import 'dart:typed_data';

import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:mime/mime.dart';

typedef PdfPage = ({int count, Uint8List bytes});
typedef PdfDocument = ({
  Future<PdfPage?> Function(int) page,
  Future<void> Function() close,
});
typedef OpenPdf = Future<PdfDocument> Function(Uint8List bytes);

const pdfPreviewExtent = 1536;

enum AttachmentSource { camera, photos, files, screenshot }

typedef AttachmentInput = ({
  String name,
  Future<int?> Function() length,
  Future<Uint8List> Function() readAsBytes,
});

const foldersNotAttachable = 'Folders cannot be attached.';

int remainingAttachmentBytes(List<OutgoingAttachment> files) {
  var remaining = maxAttachmentBytes;
  for (final file in files) {
    remaining -= file.bytes.length;
  }
  return remaining;
}

Future<List<OutgoingAttachment>> readAttachments(
  Iterable<AttachmentInput> files,
  List<OutgoingAttachment> existing, {
  required AttachmentSource source,
}) async {
  if (files.length + existing.length > maxAttachmentCount) {
    throw const AttachmentSelectionException(tooManyAttachments);
  }
  var remaining = remainingAttachmentBytes(existing);
  const tooLarge = AttachmentSelectionException(attachmentsTooLarge);
  final result = <OutgoingAttachment>[];
  for (final file in files) {
    final size = await file.length();
    if (size != null && size > remaining) throw tooLarge;
    final bytes = await file.readAsBytes();
    if (bytes.length > remaining) throw tooLarge;
    remaining -= bytes.length;
    final mime = lookupMimeType(file.name, headerBytes: bytes);
    result.add(
      OutgoingAttachment(
        name: file.name,
        mimeType: mime ?? 'application/octet-stream',
        bytes: bytes,
        inlineImage:
            source != AttachmentSource.files &&
            (mime?.startsWith('image/') ?? false),
      ),
    );
  }
  final error = outgoingAttachmentValidationError([...existing, ...result]);
  if (error != null) throw AttachmentSelectionException(error);
  return result;
}

final class const AttachmentSaveDenied({required final bool photo})
    implements Exception;

abstract interface class AttachmentFiles() {
  Future<List<OutgoingAttachment>> pick(
    AttachmentSource source,
    List<OutgoingAttachment> existing,
  );

  /// The files or the picture that were copied. Null when there are none, or
  /// when text is what was copied.
  Future<List<OutgoingAttachment>?> paste(List<OutgoingAttachment> existing);

  Future<bool> save({
    required String name,
    required String mimeType,
    required Uint8List bytes,
  });
}

final class const AttachmentSelectionException(final String message)
    implements Exception;
