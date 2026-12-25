import 'dart:io';
import 'dart:typed_data';

import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/voice_playback.dart';
import 'package:apollo/chat/domain/voice_recorder.dart';
import 'package:material_ui/material_ui.dart';

final class const VideoFiles({
  required final Future<File> Function(ChatAttachment, void Function(double))
  open,
  required final Future<bool> Function(ChatAttachment, File) save,
  required final Future<Directory> Function() temporaryDirectory,
  required final Uint8List? Function(ChatAttachment) poster,
  required final void Function(ChatAttachment, Uint8List) remember,
});

class const AttachmentScope({
  required final AttachmentFiles files,
  required final VoiceRecorder recorder,
  required final VoicePlayback playback,
  required final Future<Uint8List> Function(ChatAttachment) download,
  required final VideoFiles videos,
  required final OpenPdf openPdf,
  required super.child,
  super.key,
}) extends InheritedWidget {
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
