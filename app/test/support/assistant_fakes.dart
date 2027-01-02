import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/assistant/data/android_assistant.dart';
import 'package:apollo/assistant/domain/assistant_bubble.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/assistant_preferences.dart';
import 'package:apollo/assistant/domain/assistant_system.dart';
import 'package:apollo/assistant/domain/auto_dismiss.dart';
import 'package:apollo/assistant/domain/birthday.dart';
import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/assistant/domain/last_assistant_view.dart';
import 'package:apollo/assistant/domain/live_introduction.dart';
import 'package:apollo/assistant/domain/pip_bedtime.dart';
import 'package:apollo/assistant/domain/pip_hat.dart';
import 'package:apollo/assistant/domain/pip_hat_rotation.dart';
import 'package:apollo/assistant/presentation/auto_dismiss_controller.dart';

final class FakeAssistantPlatform
    implements AssistantPlatform, BubbleHandover, BubbleRoom {
  @override
  AssistantSystem system = androidSystem;
  bool handsBubbleOver = true;
  final _events = StreamController<AssistantEvent>.broadcast(sync: true);
  final List<AssistantFrame> renders = [];
  final List<CallLoudness> loudness = [];
  AssistantState currentState = (
    selected: true,
    screenAccess: true,
    microphone: true,
  );
  ScreenCapture screen = (image: Uint8List.fromList([1]), app: 'Chrome');
  AssistantFailure? failure;

  /// Android refuses the sheet, as it does on a locked device.
  bool refusesSheet = false;
  ScreenCaptureFailure? captureFailure;
  Completer<ScreenCapture>? pendingCapture;
  int settingsOpenings = 0;
  int screenAccessRequests = 0;
  int stateReads = 0;
  int microphoneRequests = 0;
  MicrophonePermission microphoneRefusal = MicrophonePermission.denied;
  void Function()? onMicrophoneRequest;
  int microphoneSettingsOpenings = 0;
  int controlSettingsOpenings = 0;
  int screenSettingsOpenings = 0;
  bool showsBubble = true;
  void Function()? onBubbleRequest;
  AssistantEntrance entrance = (bubble: 7, from: null);
  int takeovers = 0;
  final List<OrbPlace> flight = [];
  int landings = 0;
  int givebacks = 0;
  List<ViewPart> freeParts = const [];
  int bubbleTouches = 0;
  int closes = 0;
  int dismissals = 0;
  int sheetOpenings = 0;
  int appOpenings = 0;
  int captures = 0;
  final List<Uri> links = [];
  final List<String> messages = [];
  bool opensLinks = true;

  void emit(AssistantEvent event) => _events.add(event);

  @override
  BubbleHandover? get handover => handsBubbleOver ? this : null;

  @override
  BubbleRoom get room => this;

  @override
  Stream<AssistantEvent> get events => _events.stream;

  @override
  Future<AssistantState> state() async {
    stateReads++;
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
  Future<void> openMicrophoneSettings() async {
    _throwFailure();
    microphoneSettingsOpenings++;
  }

  @override
  Future<void> openScreenSettings() async {
    _throwFailure();
    screenSettingsOpenings++;
  }

  @override
  Future<void> openControlSettings() async {
    _throwFailure();
    controlSettingsOpenings++;
  }

  @override
  Future<void> showMessage(String text) async {
    _throwFailure();
    messages.add(text);
  }

  @override
  Future<void> render(AssistantFrame frame) async {
    _throwFailure();
    renders.add(frame);
  }

  @override
  Future<void> showLoudness(CallLoudness loudness) async {
    _throwFailure();
    this.loudness.add(loudness);
  }

  @override
  Future<AssistantEntrance> enter() async {
    _throwFailure();
    return entrance;
  }

  @override
  Future<void> takeOver() async {
    _throwFailure();
    takeovers++;
  }

  @override
  Future<void> showFlight(OrbPlace place, {required bool isLanded}) async {
    _throwFailure();
    flight.add(place);
    if (isLanded) landings++;
  }

  @override
  Future<void> giveBack() async {
    _throwFailure();
    givebacks++;
  }

  @override
  Future<void> keepFree(List<ViewPart> parts) async => freeParts = parts;

  @override
  Future<void> touchBubble() async {
    _throwFailure();
    bubbleTouches++;
  }

  @override
  Future<void> close() async {
    _throwFailure();
    closes++;
  }

  @override
  Future<void> dismiss() async {
    _throwFailure();
    dismissals++;
  }

  @override
  Future<void> openSheet() async {
    _throwFailure();
    if (refusesSheet) throw AssistantFailure.failed;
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

final class MemoryAssistantPreferencesRepository
    implements AssistantPreferencesRepository {
  bool seesScreen = true;

  @override
  Future<bool> maySeeScreen() async => seesScreen;

  @override
  Future<void> setMaySeeScreen({required bool allowed}) async =>
      seesScreen = allowed;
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
  Map<String, DateTime>? stored;

  @override
  Future<Map<String, DateTime>?> load() async => stored;

  @override
  Future<void> save(Map<String, DateTime> chats) async => stored = chats;

  @override
  Future<void> clear() async => stored = null;
}

final class MemoryAutoDismissRepository implements AutoDismissRepository {
  Duration? stored;
  bool saves = true;

  @override
  Future<Duration?> load() async => stored;

  @override
  Future<void> save(Duration? after) async =>
      saves ? stored = after : throw const FormatException();
}

Future<AutoDismissController> memoryAutoDismiss() =>
    AutoDismissController.load(MemoryAutoDismissRepository());

final class MemoryAssistantViewRepository implements AssistantViewRepository {
  AssistantView? stored;

  @override
  Future<AssistantView?> load() async => stored;

  @override
  Future<void> save(AssistantView view) async => stored = view;
}

final class MemoryAssistantBubbleRepository
    implements AssistantBubbleRepository {
  final _changes = StreamController<void>.broadcast(sync: true);
  bool alwaysShown = false;
  bool isPaired = true;
  PipHat hat = PipHat.none;
  DateTime? hatChanged;
  bool savesHat = true;
  PipHatRotation hatRotation = defaultPipHatRotation;
  bool savesHatRotation = true;
  bool holidayOverride = false;
  bool savesHolidayOverride = true;
  Birthday? storedBirthday;
  bool savesBirthday = true;
  PipBedtime bedtime = defaultPipBedtime;
  bool savesBedtime = true;
  final List<AssistantBubbleReport> reports = [];
  bool hasChats = false;

  void change(void Function() change) {
    change();
    _changes.add(null);
  }

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<Map<String, Object?>> stored() async => const {};

  @override
  Future<void> setDismissed({required bool isDismissed}) async {}

  @override
  Future<void> setPinned({required bool isPinned}) async {}

  @override
  Future<bool> isAlwaysShown() async => alwaysShown;

  @override
  Future<void> setAlwaysShown({required bool shown}) async =>
      alwaysShown = shown;

  @override
  Future<PipHat> pipHat() async => hat;

  @override
  Future<void> setPipHat(PipHat hat) async =>
      savesHat ? this.hat = hat : throw const FormatException();

  @override
  Future<void> changePipHat(PipHat hat, {required DateTime at}) async =>
      change(() {
        this.hat = hat;
        hatChanged = at;
      });

  @override
  Future<PipHatRotation> pipHatRotation() async => hatRotation;

  @override
  Future<void> setPipHatRotation(PipHatRotation rotation) async =>
      savesHatRotation ? hatRotation = rotation : throw const FormatException();

  @override
  Future<bool> overridesHatOnHolidays() async => holidayOverride;

  @override
  Future<void> setOverridesHatOnHolidays({required bool overrides}) async =>
      savesHolidayOverride
      ? holidayOverride = overrides
      : throw const FormatException();

  @override
  Future<Birthday?> birthday() async => storedBirthday;

  @override
  Future<void> setBirthday(Birthday? birthday) async =>
      savesBirthday ? storedBirthday = birthday : throw const FormatException();

  @override
  Future<PipBedtime> pipBedtime() async => bedtime;

  @override
  Future<void> setPipBedtime(PipBedtime bedtime) async =>
      savesBedtime ? this.bedtime = bedtime : throw const FormatException();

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
