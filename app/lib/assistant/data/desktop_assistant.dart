import 'package:apollo/assistant/data/desktop_call_side.dart';
import 'package:apollo/assistant/data/desktop_messages.dart';
import 'package:apollo/assistant/data/desktop_pip.dart';
import 'package:apollo/assistant/data/desktop_screen.dart';
import 'package:apollo/assistant/data/desktop_sheet.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/assistant_system.dart';
import 'package:apollo/desktop/domain/computer_state.dart';
import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/live/data/desktop_microphone.dart';
import 'package:flutter/services.dart';

/// [shortcut] is the one that opens the assistant.
AssistantSystem macSystem(String shortcut) => (
  name: 'macOS',
  device: 'Mac',
  gesture: 'Press $shortcut',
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
  screenAccess: (
    question:
        'macOS asks twice whether Apollo may see your screen. First turn on '
        'Apollo in System Settings, then choose Allow.',
    help:
        'Turn on Apollo in System Settings, under Privacy & Security, '
        'Screen & System Audio Recording.',
  ),
);

/// Windows has `ms-settings:privacy-microphone`.
final Uri macMicrophoneSettings = Uri.parse(
  'x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone',
);

final Uri macScreenSettings = Uri.parse(
  'x-apple.systempreferences:com.apple.preference.security?'
  'Privacy_ScreenCapture',
);

final Uri macControlSettings = Uri.parse(
  'x-apple.systempreferences:com.apple.preference.security?'
  'Privacy_Accessibility',
);

final class const DesktopAssistant(
  final AssistantSystem Function() _system, {
  required final DesktopSheet sheet,
  required final DesktopPip pip,
  required final DesktopCallSide callSide,
  required final DesktopMessages _messages,
  required final Displays _displays,
  required final ComputerStateSource _computer,
  required final DesktopMicrophone _microphone,
  required final DesktopScreen _screen,
  required final Uri _microphoneSettings,
  required final Uri _screenSettings,
  required final Uri _controlSettings,
  required final Future<bool> Function(Uri uri) _launch,
  required final Future<void> Function() _openApp,
}) implements AssistantPlatform {
  @override
  AssistantSystem get system => _system();

  @override
  BubbleHandover? get handover => pip.handover;

  @override
  BubbleRoom? get room => null;

  @override
  Stream<AssistantEvent> get events => sheet.events;

  @override
  Future<AssistantState> state() async => (
    selected: true,
    screenAccess: await _attempt(_screen.isAllowed),
    microphone: await _attempt(_microphone.isAllowed),
  );

  @override
  Future<AssistantState> openAssistantSettings() => _fail();

  @override
  Future<AssistantState> requestScreenAccess() async {
    await _attempt(_screen.request);
    return await state();
  }

  @override
  Future<MicrophonePermission> requestMicrophone() async =>
      await sheet.keepDuring(() => _attempt(_microphone.request))
      ? MicrophonePermission.granted
      : MicrophonePermission.blocked;

  @override
  Future<bool> canShowBubble() async => true;

  @override
  Future<bool> requestBubble() async => true;

  @override
  Future<void> openMicrophoneSettings() => _openSettings(_microphoneSettings);

  @override
  Future<void> openScreenSettings() => _openSettings(_screenSettings);

  @override
  Future<void> openControlSettings() => _openSettings(_controlSettings);

  @override
  Future<void> render(AssistantFrame frame) async {
    pip.render(frame);
    callSide.render(frame);
  }

  @override
  Future<void> showLoudness(CallLoudness loudness) async =>
      pip.figure.hear(user: loudness.user, voice: loudness.voice);

  @override
  Future<void> touchBubble() async => pip.figure.touch();

  @override
  Future<void> close() => sheet.close();

  @override
  Future<void> dismiss() => sheet.dismiss();

  @override
  Future<void> openSheet() => sheet.open(resume: true);

  @override
  Future<void> openApp() async {
    pip.stay();
    await sheet.close();
    await _openApp();
  }

  /// Fails while nobody could see it.
  @override
  Future<void> showMessage(String text) async {
    if (!await _isScreenSeen()) throw AssistantFailure.failed;
    try {
      await _messages.show(text);
    } on Exception {
      throw AssistantFailure.failed;
    }
  }

  @override
  Future<bool> openLink(Uri uri) async {
    final isOpen = await _attempt(() => _launch(uri));
    if (isOpen) await sheet.close();
    return isOpen;
  }

  @override
  Future<ScreenCapture> capture() async {
    final display = await _seenDisplay();
    final picture = await sheet.keepDuring(() => _screen.capture(display));
    await _seenDisplay();
    return picture;
  }

  /// The one with the assistant, as long as Hermes may look and the user can
  /// see it. Without the sheet and Pip, that is the one with the pointer.
  Future<String> _seenDisplay() async {
    final isScreenSeen = await _isScreenSeen();
    final mayLook = sheet.isOpen || pip.holdsChat;
    if (!isScreenSeen || !mayLook) throw ScreenCaptureFailure.closed;
    final shown = sheet.isOpen
        ? sheet.place.value?.center.display
        : pip.display;
    return shown ?? (await _displays.pointer()).display;
  }

  Future<bool> _isScreenSeen() async {
    final state = await _computer.state();
    return !state.isLocked && !state.isScreenOff;
  }

  Future<void> _openSettings(Uri page) async {
    final isOpen = await _attempt(() => _launch(page));
    if (!isOpen) throw AssistantFailure.failed;
  }

  Future<T> _attempt<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PlatformException {
      throw AssistantFailure.failed;
    }
  }

  Future<Never> _fail() async => throw AssistantFailure.failed;
}
