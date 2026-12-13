import 'dart:convert';
import 'dart:typed_data';

import 'package:apollo/shared/collections/list_equality.dart';
import 'package:meta/meta.dart';

const maxAttachmentCount = 25;
const tooManyAttachments =
    'Attach up to $maxAttachmentCount files per message.';
const int _bytesPerMiB = 1024 * 1024;
const int maxAttachmentBytes = 128 * _bytesPerMiB;
const attachmentsTooLarge =
    'Attachments must total ${maxAttachmentBytes ~/ _bytesPerMiB} MiB or less.';
const _maxMetadataLength = 255;

const voiceMemoMimeType = 'audio/mp4';
const _voicePrefix = 'voice-';
const _voiceExtension = '.m4a';
final _voiceName = RegExp(
  '^$_voicePrefix[0-9]+${RegExp.escape(_voiceExtension)}\$',
);

String voiceMemoName(DateTime recordedAt) =>
    '$_voicePrefix${recordedAt.millisecondsSinceEpoch}$_voiceExtension';

abstract interface class AttachmentMetadata {
  String get name;
  String get mimeType;
}

bool isVoiceMessage(String text, Iterable<AttachmentMetadata> files) {
  if (files.length != 1 || text.trim().isNotEmpty) return false;
  final file = files.first;
  return file.mimeType == voiceMemoMimeType && _voiceName.hasMatch(file.name);
}

final _unsafeName = RegExp(r'[/\\:\x00-\x1f\x7f-\x9f]');
final _attachmentId = RegExp(r'^[0-9a-f]{32}$');
final _mimeType = RegExp(r'^[a-zA-Z0-9!#$&^_.+-]+/[a-zA-Z0-9!#$&^_.+-]+$');

bool isSafeAttachmentName(String name) =>
    name.isNotEmpty &&
    name.trim() == name &&
    !name.startsWith('.') &&
    !name.endsWith('.') &&
    !_unsafeName.hasMatch(name) &&
    utf8.encode(name).length <= _maxMetadataLength;

bool isValidAttachmentMimeType(String mimeType) =>
    mimeType.length <= _maxMetadataLength && _mimeType.hasMatch(mimeType);

@immutable
final class ChatAttachment implements AttachmentMetadata {
  const new({
    required this.id,
    required this.name,
    required this.mimeType,
    required this.sizeBytes,
    this.inlineImage = false,
  });

  final String id;
  @override
  final String name;
  @override
  final String mimeType;
  final int sizeBytes;
  final bool inlineImage;

  bool get isValid =>
      _attachmentId.hasMatch(id) &&
      isSafeAttachmentName(name) &&
      isValidAttachmentMimeType(mimeType) &&
      sizeBytes > 0 &&
      sizeBytes <= maxAttachmentBytes;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChatAttachment &&
          id == other.id &&
          name == other.name &&
          mimeType == other.mimeType &&
          sizeBytes == other.sizeBytes &&
          inlineImage == other.inlineImage;

  @override
  int get hashCode => Object.hash(id, name, mimeType, sizeBytes, inlineImage);
}

@immutable
final class OutgoingAttachment implements AttachmentMetadata {
  new({
    required this.name,
    required this.mimeType,
    required Uint8List bytes,
    this.inlineImage = false,
  }) : bytes = bytes.asUnmodifiableView();

  @override
  final String name;
  @override
  final String mimeType;
  final Uint8List bytes;
  final bool inlineImage;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OutgoingAttachment &&
          name == other.name &&
          mimeType == other.mimeType &&
          inlineImage == other.inlineImage &&
          listsEqual(bytes, other.bytes);

  @override
  int get hashCode => Object.hash(name, mimeType, bytes.length, inlineImage);
}

String? outgoingAttachmentValidationError(List<OutgoingAttachment> files) {
  if (files.length > maxAttachmentCount) {
    return tooManyAttachments;
  }
  var total = 0;
  for (final file in files) {
    if (!isSafeAttachmentName(file.name)) {
      return 'Choose a file with a valid name.';
    }
    if (!isValidAttachmentMimeType(file.mimeType)) {
      return 'The file type is invalid.';
    }
    if (file.bytes.isEmpty) {
      return 'Empty files cannot be sent.';
    }
    total += file.bytes.length;
    if (total > maxAttachmentBytes) {
      return attachmentsTooLarge;
    }
  }
  return null;
}
