import 'dart:io';

import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/voice_recorder.dart';
import 'package:record/record.dart';

final class NativeVoiceRecorder implements VoiceRecorder {
  const new({
    required this.clock,
    required this.temporaryDirectory,
    required this.createRecorder,
    required this.pausePlayback,
    this.onMicrophoneUse,
  });

  final ChatClock clock;
  final Future<Directory> Function() temporaryDirectory;
  final AudioRecorder Function() createRecorder;
  final Future<void> Function() pausePlayback;
  final Future<void> Function(bool)? onMicrophoneUse;

  @override
  Future<({VoiceRecording? recording, MicrophoneAccess access})> start() async {
    final recorder = createRecorder();
    Directory? folder;
    var started = false;
    try {
      await onMicrophoneUse?.call(true);
      if (!await recorder.hasPermission(request: false)) {
        final allowed = await recorder.hasPermission();
        return (
          recording: null,
          access: allowed ? MicrophoneAccess.enabled : MicrophoneAccess.denied,
        );
      }
      await pausePlayback();
      folder = await (await temporaryDirectory()).createTemp('voice-');
      final name = voiceMemoName(clock.now());
      final file = File.fromUri(folder.uri.resolve(name));
      await recorder.start(
        const RecordConfig(bitRate: 64000, numChannels: 1),
        path: file.path,
      );
      started = true;
      return (
        recording: _NativeRecording(recorder, file, name, onMicrophoneUse),
        access: MicrophoneAccess.enabled,
      );
    } finally {
      if (!started) await _discard(recorder, folder, onMicrophoneUse);
    }
  }
}

final class _NativeRecording implements VoiceRecording {
  const new(this.recorder, this.file, this.name, this.onMicrophoneUse);

  final Future<void> Function(bool)? onMicrophoneUse;
  final AudioRecorder recorder;
  final File file;
  final String name;

  @override
  Future<OutgoingAttachment> finish() async {
    try {
      final path = await recorder.stop();
      if (path == null || await file.length() > maxAttachmentBytes) {
        throw const FileSystemException('Recording unavailable or too large');
      }
      return OutgoingAttachment(
        name: name,
        mimeType: voiceMemoMimeType,
        bytes: await file.readAsBytes(),
      );
    } finally {
      await _discard(recorder, file.parent, onMicrophoneUse);
    }
  }

  @override
  Future<void> cancel() async {
    try {
      await recorder.cancel();
    } finally {
      await _discard(recorder, file.parent, onMicrophoneUse);
    }
  }
}

Future<void> _discard(
  AudioRecorder recorder,
  Directory? folder,
  Future<void> Function(bool)? onMicrophoneUse,
) async {
  try {
    await recorder.dispose();
  } finally {
    try {
      await onMicrophoneUse?.call(false);
    } finally {
      await folder?.delete(recursive: true);
    }
  }
}
