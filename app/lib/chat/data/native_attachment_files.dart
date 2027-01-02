import 'dart:io';
import 'dart:math' as math;

import 'package:apollo/chat/data/copied_files.dart';
import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';
import 'package:pdfx/pdfx.dart' as pdfx;

final class const NativeAttachmentFiles(
  final FilePickerPlatform _picker, {
  required final ImagePicker camera,
  required final DateTime Function() now,
  required final bool clearTemporaryFiles,
  required final AttachmentStorage storage,
  required final Future<Uint8List?> Function()? screenshot,
  final Future<void> Function(bool)? onPickerVisibility,

  /// Null where the keyboard brings its pictures by itself, as on a phone.
  final Future<CopiedFiles?> Function()? copied,
}) implements AttachmentFiles {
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

  @override
  Future<List<OutgoingAttachment>?> paste(
    List<OutgoingAttachment> existing,
  ) async => switch (await copied?.call()) {
    null => null,
    (:final files, :final source) => await readAttachments(
      files,
      existing,
      source: source,
    ),
  };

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
    final isJpeg = lookupMimeType('', headerBytes: bytes) == 'image/jpeg';
    return await readAttachments(
      [
        (
          name:
              'screenshot-${now().millisecondsSinceEpoch}'
              '.${isJpeg ? 'jpg' : 'png'}',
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
            name: 'photo-${now().millisecondsSinceEpoch}.jpg',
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

  OpenPdf get openPdf => storage.openPdf;

  Future<bool> saveVideo(ChatAttachment video, File source) =>
      storage.saveVideo(video, source);

  @override
  Future<bool> save({
    required String name,
    required String mimeType,
    required Uint8List bytes,
  }) => storage.save(name, mimeType, bytes);
}

sealed class const AttachmentStorage() {
  Future<bool> save(String name, String mimeType, Uint8List bytes);
  Future<bool> saveVideo(ChatAttachment video, File source);
  Future<PdfDocument> openPdf(Uint8List bytes);
}

final class const MobileAttachmentStorage(
  final MethodChannel _channel,
  final Future<Directory> Function() _temporaryDirectory,
) extends AttachmentStorage {
  @override
  Future<PdfDocument> openPdf(Uint8List bytes) async {
    final root = await _temporaryDirectory();
    final staging = await root.createTemp('apollo-pdf-');
    final file = File('${staging.path}/preview.pdf');
    try {
      await file.writeAsBytes(bytes);
    } on FileSystemException {
      await staging.delete(recursive: true);
      rethrow;
    }
    Future<PdfPage?> render(int index) async {
      final page = await _channel.invokeMapMethod<String, Object?>('pdfPage', {
        'path': file.path,
        'index': index,
        'extent': pdfPreviewExtent,
      });
      if (page case {
        'count': final int count,
        'bytes': final Uint8List image,
      }) {
        return (count: count, bytes: image);
      }
      return null;
    }

    return (
      page: render,
      close: () async {
        await staging.delete(recursive: true);
      },
    );
  }

  @override
  Future<bool> saveVideo(ChatAttachment video, File source) async {
    _validateName(video.name);
    return await _export(video.name, video.mimeType, source);
  }

  @override
  Future<bool> save(String name, String mimeType, Uint8List bytes) async {
    _validateName(name);
    final root = await _temporaryDirectory();
    final staging = await root.createTemp('apollo-save-');
    try {
      final file = File('${staging.path}/$name');
      await file.writeAsBytes(bytes);
      return await _export(name, mimeType, file);
    } finally {
      await staging.delete(recursive: true);
    }
  }

  Future<bool> _export(String name, String mimeType, File source) async {
    final type = mimeType.toLowerCase();
    final photo = switch (type) {
      'image/jpeg' ||
      'image/png' ||
      'image/gif' ||
      'image/webp' ||
      'image/heic' ||
      'image/heif' ||
      'image/avif' ||
      'image/bmp' ||
      'image/tiff' => true,
      _ => false,
    };
    try {
      final saved = await _channel.invokeMethod<bool>(
        photo ? 'savePhoto' : 'saveDownload',
        {'name': name, 'mimeType': type, 'path': source.path},
      );
      return saved!;
    } on PlatformException catch (error) {
      if (error.code != 'permission_denied') rethrow;
      throw AttachmentSaveDenied(photo: photo);
    }
  }
}

void _validateName(String name) {
  if (!isSafeAttachmentName(name)) {
    throw const FileSystemException('Invalid attachment name');
  }
}

final class const DesktopDownloads(
  final Future<Directory?> Function() _downloadsDirectory,
) extends AttachmentStorage {
  @override
  Future<PdfDocument> openPdf(Uint8List bytes) async {
    final document = await pdfx.PdfDocument.openData(bytes);
    Future<PdfPage?> render(int index) async {
      final page = await document.getPage(index + 1);
      try {
        final scale = pdfPreviewExtent / math.max(page.width, page.height);
        final image = await page.render(
          width: page.width * scale,
          height: page.height * scale,
          format: pdfx.PdfPageImageFormat.png,
          backgroundColor: '#FFFFFF',
        );
        if (image == null) return null;
        return (count: document.pagesCount, bytes: image.bytes);
      } finally {
        await page.close();
      }
    }

    return (page: render, close: document.close);
  }

  @override
  Future<bool> saveVideo(ChatAttachment video, File source) => _saveDownload(
    video.name,
    (target) => source.openRead().pipe(target.openWrite()),
  );

  @override
  Future<bool> save(String name, String mimeType, Uint8List bytes) =>
      _saveDownload(name, (target) => target.writeAsBytes(bytes, flush: true));

  Future<bool> _saveDownload(
    String name,
    Future<void> Function(File) write,
  ) async {
    _validateName(name);
    final directory = await _downloadsDirectory();
    if (directory == null) {
      throw const FileSystemException('Downloads folder unavailable');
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
        return true;
      } on FileSystemException {
        await file.delete();
        rethrow;
      }
    }
  }
}
