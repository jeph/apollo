import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/assistant_preferences.dart';
import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/voice_recorder.dart';

typedef AssistantRender = ({
  AssistantMood mood,
  bool dark,
  String? title,
  AssistantOrb? orb,
});

final class FakeAssistantPlatform implements AssistantPlatform {
  final _events = StreamController<AssistantEvent>.broadcast(sync: true);
  final List<AssistantRender> renders = [];
  AssistantState currentState = (
    supported: true,
    selected: true,
    screenAccess: true,
    microphone: true,
    open: false,
  );
  ScreenCapture screen = (image: Uint8List.fromList([1]), app: 'Chrome');
  AssistantFailure? failure;
  ScreenCaptureFailure? captureFailure;
  Completer<ScreenCapture>? pendingCapture;
  int settingsOpenings = 0;
  int screenAccessRequests = 0;
  int microphoneRequests = 0;
  int closes = 0;
  int appOpenings = 0;
  int captures = 0;
  final List<Uri> links = [];
  bool opensLinks = true;

  void emit(AssistantEvent event) => _events.add(event);

  @override
  Stream<AssistantEvent> get events => _events.stream;

  @override
  Future<AssistantState> state() async {
    _throwFailure();
    return currentState;
  }

  @override
  Future<AssistantState> openAssistantSettings() {
    settingsOpenings++;
    return state();
  }

  @override
  Future<AssistantState> requestScreenAccess() {
    screenAccessRequests++;
    return state();
  }

  @override
  Future<AssistantState> requestMicrophone() {
    microphoneRequests++;
    return state();
  }

  @override
  Future<void> render({
    required AssistantMood mood,
    required bool dark,
    required String? title,
    required AssistantOrb? orb,
  }) async {
    _throwFailure();
    renders.add((mood: mood, dark: dark, title: title, orb: orb));
  }

  @override
  Future<void> close() async {
    _throwFailure();
    closes++;
  }

  @override
  Future<void> openApp() async {
    _throwFailure();
    appOpenings++;
  }

  @override
  Future<bool> openLink(Uri uri) async {
    _throwFailure();
    links.add(uri);
    return opensLinks;
  }

  @override
  Future<ScreenCapture> capture() async {
    captures++;
    if (captureFailure case final failure?) throw failure;
    if (pendingCapture case final pending?) return await pending.future;
    return screen;
  }

  void _throwFailure() {
    if (failure case final failure?) throw failure;
  }
}

const AssistantPreferences readingAloud = (
  screenAccess: true,
  readAloud: true,
  voice: null,
);

final class MemoryAssistantPreferencesRepository
    implements AssistantPreferencesRepository {
  new([this.stored = defaultAssistantPreferences]);

  AssistantPreferences stored;

  @override
  Future<AssistantPreferences> load() async => stored;

  @override
  Future<void> save(AssistantPreferences preferences) async {
    stored = preferences;
  }
}

final class MemoryRemovedChatsRepository implements RemovedChatsRepository {
  Map<String, int?> stored = {};

  @override
  Future<Map<String, int?>> load() async => Map.of(stored);

  @override
  Future<void> save(Map<String, int?> latestMessageIds) async {
    stored = latestMessageIds;
  }
}

final class FakeVoiceRecorder implements VoiceRecorder, VoiceRecording {
  final clip = OutgoingAttachment(
    name: voiceMemoName(DateTime.utc(2026, 12, 22)),
    mimeType: voiceMemoMimeType,
    bytes: Uint8List.fromList([1, 2, 3]),
  );
  MicrophoneAccess access = MicrophoneAccess.enabled;
  int discarded = 0;
  Future<void>? saving;

  @override
  Future<({VoiceRecording? recording, MicrophoneAccess access})> start() async {
    return (
      recording: access == MicrophoneAccess.enabled ? this : null,
      access: access,
    );
  }

  @override
  Future<OutgoingAttachment> finish() async {
    await saving;
    return clip;
  }

  @override
  Future<void> cancel() async => discarded++;
}
