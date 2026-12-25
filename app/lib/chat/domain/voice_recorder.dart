import 'package:apollo/chat/domain/chat_attachment.dart';

const maxVoiceMessageDuration = Duration(minutes: 10);

enum MicrophoneAccess { enabled, denied, usedByLive }

abstract interface class VoiceRecorder() {
  Future<({VoiceRecording? recording, MicrophoneAccess access})> start();
}

abstract interface class VoiceRecording() {
  Future<OutgoingAttachment> finish();
  Future<void> cancel();
}
