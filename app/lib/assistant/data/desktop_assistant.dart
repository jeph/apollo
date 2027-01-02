import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/assistant_system.dart';
import 'package:apollo/live/data/desktop_microphone.dart';
import 'package:flutter/services.dart';

const AssistantSystem macSystem = (
  name: 'macOS',
  gesture: 'Press ⇧⌥Space',
  hasDefaultAssistant: false,
  pointing: 'clicks',
  microphoneHelp:
      'Allow it under Privacy & Security in System Settings, then restart '
      'Apollo.',
  bubbleHelp: null,
  deviceControl: (
    name: 'control of your Mac',
    help: 'Allow Apollo under Privacy & Security in System Settings.',
  ),
);

/// Windows has `ms-settings:privacy-microphone`.
final Uri macMicrophoneSettings = Uri.parse(
  'x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone',
);

/// Without a window for the sheet, so it never opens and nothing is shown.
final class const DesktopAssistant(
  @override final AssistantSystem system, {
  required final DesktopMicrophone _microphone,
  required final Uri _microphoneSettings,
  required final Future<bool> Function(Uri uri) _launch,
  required final Future<void> Function() _openApp,
}) implements AssistantPlatform {
  @override
  BubbleHandover? get handover => null;

  @override
  Stream<AssistantEvent> get events => const Stream.empty();

  @override
  Future<AssistantState> state() async => (
    selected: true,
    screenAccess: false,
    microphone: await _attempt(_microphone.isAllowed),
  );

  @override
  Future<AssistantState> openAssistantSettings() => _fail();

  @override
  Future<AssistantState> requestScreenAccess() => _fail();

  @override
  Future<MicrophonePermission> requestMicrophone() async =>
      await _attempt(_microphone.request)
      ? MicrophonePermission.granted
      : MicrophonePermission.blocked;

  @override
  Future<bool> canShowBubble() async => true;

  @override
  Future<bool> requestBubble() async => true;

  @override
  Future<void> openMicrophoneSettings() async {
    final isOpen = await _attempt(() => _launch(_microphoneSettings));
    if (!isOpen) throw AssistantFailure.failed;
  }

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
  Future<void> openApp() => _openApp();

  @override
  Future<void> showMessage(String text) => _fail();

  @override
  Future<bool> openLink(Uri uri) => _fail();

  @override
  Future<ScreenCapture> capture() async => throw ScreenCaptureFailure.failed;

  Future<T> _attempt<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PlatformException {
      throw AssistantFailure.failed;
    }
  }

  Future<Never> _fail() async => throw AssistantFailure.failed;
}
