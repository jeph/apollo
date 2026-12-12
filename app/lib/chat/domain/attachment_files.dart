import 'dart:typed_data';

import 'package:apollo/chat/domain/chat_attachment.dart';

enum AttachmentSource { photos, files }

abstract interface class AttachmentFiles {
  Future<List<OutgoingAttachment>> pick(
    AttachmentSource source,
    List<OutgoingAttachment> existing,
  );

  Future<bool> save({
    required String name,
    required String mimeType,
    required Uint8List bytes,
  });
}

final class AttachmentSelectionException implements Exception {
  const new(this.message);

  final String message;
}
