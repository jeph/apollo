import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/assistant/domain/assistant_bubble.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/assistant_preferences.dart';
import 'package:apollo/assistant/domain/bubble_approval.dart';
import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/assistant/domain/live_introduction.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/voice_recorder.dart';
import 'package:apollo/live/domain/live_state.dart';
import 'package:apollo/live/domain/screen_sharing.dart';

typedef AssistantRender = ({
  AssistantMood mood,
  AppearanceMode appearance,
  bool coversNavigationBar,
  String? title,
  OrbPlace? seat,
  BubbleLook? live,
  BubbleApproval? approval,
  ScreenSharing? sharing,
});

final class FakeAssistantPlatform implements AssistantPlatform {
  final _events = StreamController<AssistantEvent>.broadcast(sync: true);
  final List<AssistantRender> renders = [];
  final List<double> loudness = [];
  AssistantState currentState = (
    selected: true,
    screenAccess: true,
    microphone: true,
    open: false,
  );
  ScreenCapture screen = (image: Uint8List.fromList([1]), app: 'Chrome');
  AssistantFailure? failure;

  /// Android refuses the sheet, as it does on a locked phone.
  bool refusesSheet = false;
  ScreenCaptureFailure? captureFailure;
  Completer<ScreenCapture>? pendingCapture;
  int settingsOpenings = 0;
  int screenAccessRequests = 0;
  int microphoneRequests = 0;
  MicrophonePermission microphoneRefusal = MicrophonePermission.denied;
  void Function()? onMicrophoneRequest;
  int appSettingsOpenings = 0;
  bool showsBubble = true;
  void Function()? onBubbleRequest;
  AssistantEntrance entrance = (bubble: 7, from: null);
  int entrances = 0;
  int takeovers = 0;
  int closes = 0;
  int sheetOpenings = 0;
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
  Future<MicrophonePermission> requestMicrophone() async {
    microphoneRequests++;
    onMicrophoneRequest?.call();
    _throwFailure();
    return currentState.microphone
        ? MicrophonePermission.granted
        : microphoneRefusal;
  }

  @override
  Future<bool> canShowBubble() async {
    _throwFailure();
    return showsBubble;
  }

  @override
  Future<bool> requestBubble() async {
    onBubbleRequest?.call();
    return await canShowBubble();
  }

  @override
  Future<void> openAppSettings() async {
    _throwFailure();
    appSettingsOpenings++;
  }

  @override
  Future<void> render({
    required AssistantMood mood,
    required AppearanceMode appearance,
    required bool coversNavigationBar,
    required String? title,
    required OrbPlace? seat,
    required BubbleLook? live,
    required BubbleApproval? approval,
    required ScreenSharing? sharing,
  }) async {
    _throwFailure();
    renders.add((
      mood: mood,
      appearance: appearance,
      coversNavigationBar: coversNavigationBar,
      title: title,
      seat: seat,
      live: live,
      approval: approval,
      sharing: sharing,
    ));
  }

  @override
  Future<void> showLoudness(double loudness) async {
    _throwFailure();
    this.loudness.add(loudness);
  }

  @override
  Future<AssistantEntrance> enter() async {
    _throwFailure();
    entrances++;
    return entrance;
  }

  @override
  Future<void> takeOver() async {
    _throwFailure();
    takeovers++;
  }

  @override
  Future<void> close() async {
    _throwFailure();
    closes++;
  }

  @override
  Future<void> openSheet() async {
    _throwFailure();
    if (refusesSheet) throw AssistantFailure.unavailable;
    sheetOpenings++;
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

const AssistantPreferences handsFree = (
  screenAccess: true,
  sendWhenQuiet: true,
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

final class MemoryLiveIntroductionRepository
    implements LiveIntroductionRepository {
  new({this.isAccepted = false});

  bool isAccepted;

  @override
  Future<bool> wasAccepted() async => isAccepted;

  @override
  Future<void> accept() async => isAccepted = true;
}

final class MemoryChatShelfRepository implements ChatShelfRepository {
  List<String>? stored;

  @override
  Future<List<String>?> load() async => stored;

  @override
  Future<void> save(List<String> ids) async => stored = ids;

  @override
  Future<void> clear() async => stored = null;
}

final class MemoryAssistantBubbleRepository
    implements AssistantBubbleRepository {
  bool alwaysShown = false;
  final List<AssistantBubbleReport> reports = [];
  bool hasChats = false;

  @override
  Future<bool> isAlwaysShown() async => alwaysShown;

  @override
  Future<void> setAlwaysShown({required bool shown}) async =>
      alwaysShown = shown;

  @override
  Future<void> report(AssistantBubbleReport report) async {
    reports.add(report);
    hasChats = true;
  }

  @override
  Future<void> addNews(String conversationId, ChatNews news) =>
      throw UnimplementedError();

  @override
  Future<void> markRead(String conversationId, int throughId) =>
      throw UnimplementedError();

  @override
  Future<void> markAnswered(String conversationId) =>
      throw UnimplementedError();

  @override
  Future<void> forgetChats() async => hasChats = false;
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
