import 'dart:typed_data';

import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/voice_playback.dart';
import 'package:apollo/chat/domain/voice_recorder.dart';
import 'package:material_ui/material_ui.dart';

class AttachmentScope extends InheritedWidget {
  const new({
    required this.files,
    required this.recorder,
    required this.playback,
    required this.download,
    required super.child,
    super.key,
  });

  final AttachmentFiles files;
  final VoiceRecorder recorder;
  final VoicePlayback playback;
  final Future<Uint8List> Function(ChatAttachment) download;

  static AttachmentScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AttachmentScope>()!;

  @override
  bool updateShouldNotify(AttachmentScope oldWidget) =>
      oldWidget.files != files ||
      oldWidget.download != download ||
      oldWidget.recorder != recorder ||
      oldWidget.playback != playback;
}
