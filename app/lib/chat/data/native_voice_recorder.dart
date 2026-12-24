import 'dart:io';

import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/voice_recorder.dart';
import 'package:apollo/shared/microphone.dart';
import 'package:record/record.dart';

final class NativeVoiceRecorder implements VoiceRecorder {
  const new({
    required this.microphone,
    required this.clock,
    required this.temporaryDirectory,
    required this.createRecorder,
    required this.pausePlayback,
    required this.managesBluetooth,
    this.onMicrophoneUse,
  });

  final Microphone microphone;
  final ChatClock clock;
  final Future<Directory> Function() temporaryDirectory;
  final AudioRecorder Function() createRecorder;
  final Future<void> Function() pausePlayback;

  /// Whether Android should switch to the microphone of a Bluetooth headset.
  /// Before Android 12 it never did, because the app lacked a permission that
  /// Live now brings.
  final Future<bool> Function() managesBluetooth;
  final Future<void> Function(bool)? onMicrophoneUse;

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
      final name = voiceMemoName(clock.now());
      final file = File.fromUri(folder.uri.resolve(name));
      await recorder.start(
        RecordConfig(
          bitRate: 64000,
          numChannels: 1,
          androidConfig: AndroidRecordConfig(
            manageBluetooth: await managesBluetooth(),
          ),
        ),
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

final class _NativeRecording implements VoiceRecording {
  const new(
    this.claim,
    this.recorder,
    this.file,
    this.name,
    this.onMicrophoneUse,
  );

  final MicrophoneClaim claim;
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
