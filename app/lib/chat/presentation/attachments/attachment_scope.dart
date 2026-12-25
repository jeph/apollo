import 'dart:io';
import 'dart:typed_data';

import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/voice_playback.dart';
import 'package:apollo/chat/domain/voice_recorder.dart';
import 'package:material_ui/material_ui.dart';

final class VideoFiles {
  const new({
    required this.open,
    required this.save,
    required this.temporaryDirectory,
    required this.poster,
    required this.remember,
  });
  final Uint8List? Function(ChatAttachment) poster;
  final void Function(ChatAttachment, Uint8List) remember;

  final Future<File> Function(ChatAttachment, void Function(double)) open;
  final Future<bool> Function(ChatAttachment, File) save;
  final Future<Directory> Function() temporaryDirectory;
}

class AttachmentScope extends InheritedWidget {
  const new({
    required this.files,
    required this.recorder,
    required this.playback,
    required this.download,
    required this.videos,
    required this.openPdf,
    required super.child,
    super.key,
  });

  final AttachmentFiles files;
  final OpenPdf openPdf;
  final VideoFiles videos;
  final VoiceRecorder recorder;
  final VoicePlayback playback;
  final Future<Uint8List> Function(ChatAttachment) download;

  static AttachmentScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AttachmentScope>()!;

  @override
  bool updateShouldNotify(AttachmentScope oldWidget) =>
      oldWidget.files != files ||
      oldWidget.openPdf != openPdf ||
      oldWidget.videos != videos ||
      oldWidget.download != download ||
      oldWidget.recorder != recorder ||
      oldWidget.playback != playback;
}
