import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/assistant_system.dart';

const AssistantSystem macSystem = (
  name: 'macOS',
  gesture: 'Press ⇧⌥Space',
  hasDefaultAssistant: false,
  pointing: 'clicks',
  microphoneHelp: 'Allow it under Privacy & Security in System Settings.',
  bubbleHelp: null,
  deviceControl: (
    name: 'control of your Mac',
    help: 'Allow Apollo under Privacy & Security in System Settings.',
  ),
);

/// Without a window for the sheet, so it never opens and nothing is shown.
final class const DesktopAssistant(@override final AssistantSystem system)
    implements AssistantPlatform {
  @override
  BubbleHandover? get handover => null;

  @override
  Stream<AssistantEvent> get events => const Stream.empty();

  @override
  Future<AssistantState> state() async =>
      (selected: true, screenAccess: false, microphone: false);

  @override
  Future<AssistantState> openAssistantSettings() => _fail();

  @override
  Future<AssistantState> requestScreenAccess() => _fail();

  @override
  Future<MicrophonePermission> requestMicrophone() => _fail();

  @override
  Future<bool> canShowBubble() async => true;

  @override
  Future<bool> requestBubble() async => true;

  @override
  Future<void> openMicrophoneSettings() => _fail();

  @override
  Future<void> openControlSettings() => _fail();

  @override
  Future<void> render(AssistantFrame frame) => _fail();

  @override
  Future<void> showLoudness(CallLoudness loudness) => _fail();

  @override
  Future<void> touchBubble() => _fail();

  @override
  Future<void> close() => _fail();

  @override
  Future<void> dismiss() => _fail();

  @override
  Future<void> openSheet() => _fail();

  @override
  Future<void> openApp() => _fail();

  @override
  Future<void> showMessage(String text) => _fail();

  @override
  Future<bool> openLink(Uri uri) => _fail();

  @override
  Future<ScreenCapture> capture() async => throw ScreenCaptureFailure.failed;

  Future<Never> _fail() async => throw AssistantFailure.failed;
}
