import 'dart:io';

import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/voice_recorder.dart';
import 'package:apollo/shared/microphone.dart';
import 'package:record/record.dart';

final class const NativeVoiceRecorder({
  required final Microphone microphone,
  required final DateTime Function() now,
  required final Future<Directory> Function() temporaryDirectory,
  required final AudioRecorder Function() createRecorder,
  required final Future<void> Function() pausePlayback,
  final Future<void> Function(bool)? onMicrophoneUse,
}) implements VoiceRecorder {
  @override
  Future<({VoiceRecording? recording, MicrophoneAccess access})> start() async {
    final claim = microphone.claim(MicrophoneUse.voiceMessage);
    if (claim == null) {
      return (recording: null, access: MicrophoneAccess.usedByLive);
    }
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
      final name = voiceMemoName(now());
      final file = File.fromUri(folder.uri.resolve(name));
      await recorder.start(
        const RecordConfig(bitRate: 64000, numChannels: 1),
        path: file.path,
      );
      started = true;
      return (
        recording: _NativeRecording(
          claim,
          recorder,
          file,
          name,
          onMicrophoneUse,
        ),
        access: MicrophoneAccess.enabled,
      );
    } finally {
      if (!started) {
        await _discard(claim, recorder, folder, onMicrophoneUse);
      }
    }
  }
}

final class const _NativeRecording(
  final MicrophoneClaim claim,
  final AudioRecorder recorder,
  final File file,
  final String name,
  final Future<void> Function(bool)? onMicrophoneUse,
) implements VoiceRecording {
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
      await _discard(claim, recorder, file.parent, onMicrophoneUse);
    }
  }

  @override
  Future<void> cancel() async {
    try {
      await recorder.cancel();
    } finally {
      await _discard(claim, recorder, file.parent, onMicrophoneUse);
    }
  }
}

Future<void> _discard(
  MicrophoneClaim claim,
  AudioRecorder recorder,
  Directory? folder,
  Future<void> Function(bool)? onMicrophoneUse,
) async {
  try {
    await recorder.dispose();
  } finally {
    claim.release();
    try {
      await onMicrophoneUse?.call(false);
    } finally {
      await folder?.delete(recursive: true);
    }
  }
}
