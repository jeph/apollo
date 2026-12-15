import 'dart:io';

import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

final class NativeAttachmentFiles implements AttachmentFiles {
  const new(
    this._picker, {
    required this.camera,
    required this.clock,
    required this.clearTemporaryFiles,
    required this.downloadsDirectory,
    required this.screenshot,
    this.onPickerVisibility,
  });

  final ImagePicker camera;
  final Future<Uint8List?> Function()? screenshot;
  final ChatClock clock;
  final bool clearTemporaryFiles;
  final Future<Directory?> Function()? downloadsDirectory;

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
    if (source == AttachmentSource.screenshot) {
      return await _takeScreenshot(existing);
    }
    if (source == AttachmentSource.camera) {
      return await _withPicker(() => _takePhoto(existing));
    }
    return await _withPicker(() => _pickFiles(source, existing));
  }

  Future<List<OutgoingAttachment>> _pickFiles(
    AttachmentSource source,
    List<OutgoingAttachment> existing,
  ) async {
    final files = await _picker.pickFiles(
      type: source == AttachmentSource.photos ? FileType.image : FileType.any,
      darwinOptions: const DarwinOptions(
        assetRepresentationMode: DarwinAssetRepresentationMode.compatible,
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
        source: source,
      );
    } finally {
      if (clearTemporaryFiles) await _picker.clearTemporaryFiles();
    }
  }

  Future<List<OutgoingAttachment>> _takeScreenshot(
    List<OutgoingAttachment> existing,
  ) async {
    final capture = screenshot;
    if (capture == null) return const [];
    final Uint8List? image;
    try {
      image = await capture();
    } on PlatformException {
      throw const AttachmentSelectionException(
        'Couldn’t capture the screen. Try again.',
      );
    }
    final bytes = image;
    if (bytes == null) return const [];
    return await readAttachments(
      [
        (
          name: 'screenshot-${clock.now().millisecondsSinceEpoch}.png',
          length: () async => bytes.length,
          readAsBytes: () async => bytes,
        ),
      ],
      existing,
      source: AttachmentSource.screenshot,
    );
  }

  Future<List<OutgoingAttachment>> _takePhoto(
    List<OutgoingAttachment> existing,
  ) async {
    final XFile? photo;
    try {
      photo = await camera.pickImage(
        source: ImageSource.camera,
        requestFullMetadata: false,
      );
    } on PlatformException catch (error) {
      throw AttachmentSelectionException(switch (error.code) {
        'camera_access_denied' =>
          'Allow camera access in Settings to take a photo.',
        'camera_access_restricted' ||
        'no_available_camera' => 'The camera is unavailable on this device.',
        _ => 'Couldn’t take a photo. Try again.',
      });
    }
    if (photo == null) return const [];
    try {
      return await readAttachments(
        [
          (
            name: 'photo-${clock.now().millisecondsSinceEpoch}.jpg',
            length: photo.length,
            readAsBytes: photo.readAsBytes,
          ),
        ],
        existing,
        source: AttachmentSource.camera,
      );
    } finally {
      await File(photo.path).delete();
    }
  }

  Future<bool> saveVideo(ChatAttachment video, File source) async {
    if (downloadsDirectory case final resolve?) {
      final directory = await resolve();
      if (directory == null) {
        throw const FileSystemException('Downloads folder unavailable');
      }
      await _saveDownload(directory, video.name, (target) async {
        await source.openRead().pipe(target.openWrite());
      });
      return true;
    }
    if (_picker.supportsSaveFileFromStream) {
      final destination = await _withPicker(
        () => _picker.saveFileFromStream(
          fileName: video.name,
          mimeType: video.mimeType,
          data: source.openRead().map(
            (chunk) => chunk is Uint8List ? chunk : Uint8List.fromList(chunk),
          ),
        ),
      );
      return destination != null;
    }
    return await save(
      name: video.name,
      mimeType: video.mimeType,
      bytes: await source.readAsBytes(),
    );
  }

  @override
  Future<bool> save({
    required String name,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    if (downloadsDirectory case final resolve?) {
      final directory = await resolve();
      if (directory == null) {
        throw const FileSystemException('Downloads folder unavailable');
      }
      await _saveDownload(
        directory,
        name,
        (target) => target.writeAsBytes(bytes, flush: true),
      );
      return true;
    }
    final destination = await _withPicker(
      () => _picker.saveFile(fileName: name, mimeType: mimeType, bytes: bytes),
    );
    return destination != null;
  }
}

Future<void> _saveDownload(
  Directory directory,
  String name,
  Future<void> Function(File) write,
) async {
  if (!isSafeAttachmentName(name)) {
    throw const FileSystemException('Invalid attachment name');
  }
  await directory.create(recursive: true);
  final dot = name.lastIndexOf('.');
  final stem = dot < 0 ? name : name.substring(0, dot);
  final extension = dot < 0 ? '' : name.substring(dot);
  for (var copy = 0; ; copy++) {
    final filename = copy == 0 ? name : '$stem ($copy)$extension';
    final file = File('${directory.path}${Platform.pathSeparator}$filename');
    try {
      await file.create(exclusive: true);
    } on PathExistsException {
      continue;
    }
    try {
      await write(file);
      return;
    } on FileSystemException {
      await file.delete();
      rethrow;
    }
  }
}
