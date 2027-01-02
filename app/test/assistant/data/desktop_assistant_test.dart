@TestOn('mac-os || windows')
library;

import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/assistant/data/desktop_assistant.dart';
import 'package:apollo/assistant/data/desktop_call_side.dart';
import 'package:apollo/assistant/data/desktop_messages.dart';
import 'package:apollo/assistant/data/desktop_pip.dart';
import 'package:apollo/assistant/data/desktop_screen.dart';
import 'package:apollo/assistant/data/desktop_sheet.dart';
import 'package:apollo/assistant/data/pip_place_store.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/live/data/desktop_microphone.dart';
import 'package:apollo/shared/drawing/drawing_shaders.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../live/data/fake_audio_recorder.dart';
import '../../support/assistant_fakes.dart';
import '../../support/desktop_fakes.dart';

const AssistantFrame _working = (
  mood: AssistantMood.working,
  appearance: AppearanceMode.auto,
  reachesBottomEdge: false,
  title: 'Dinner',
  keepsBubble: true,
  seat: null,
  live: null,
  isChatOn: false,
  approval: null,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DesktopAssistant', () {
    late FakeRecorderSystem system;
    late List<Uri> opened;
    late bool opens;
    late FakeFloatingWindows windows;
    late FakeComputer computer;
    late FakeDisplays displays;
    late DesktopPip pip;
    late DesktopAssistant assistant;

    void answerScreen(Future<Object?> Function(MethodCall call) answer) =>
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(const MethodChannel('screen'), answer);

    setUp(() {
      answerScreen((_) async => false);
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      system = FakeRecorderSystem();
      opened = [];
      opens = true;
      windows = FakeFloatingWindows();
      computer = FakeComputer();
      displays = FakeDisplays();
      final sheet = DesktopSheet(windows: windows, displays: displays);
      pip = DesktopPip(
        windows: windows,
        displays: displays,
        bubble: MemoryAssistantBubbleRepository(),
        sheet: sheet,
        place: PipPlaceStore(SharedPreferencesAsync()),
        computer: computer,
        shaders: DrawingShaders(),
        agentName: () => 'Hermes',
        sheetPixelRatio: () => 1,
      );
      assistant = DesktopAssistant(
        () => macSystem('⇧⌥Space'),
        sheet: sheet,
        pip: pip,
        callSide: DesktopCallSide(
          windows: windows,
          displays: displays,
          seat: pip.seat,
          tell: sheet.tell,
        ),
        messages: DesktopMessages(
          windows: windows,
          displays: displays,
          announce: (_) {},
        ),
        displays: displays,
        computer: computer,
        microphone: DesktopMicrophone(system.createRecorder),
        microphoneSettings: macMicrophoneSettings,
        openApp: () async {},
        screen: const DesktopScreen(MethodChannel('screen')),
        screenSettings: macScreenSettings,
        controlSettings: macControlSettings,
        launch: (uri) async {
          opened.add(uri);
          return opens;
        },
      );
    });

    test('should picture the display with the sheet, whatever is clicked '
        'meanwhile', () async {
      final displays = <Object?>[];
      answerScreen((call) async {
        if (call.method == 'take') {
          displays.add((call.arguments as Map)['display']);
          windows.opened.single.clickOutside();
        }
        return call.method == 'take'
            ? {
                'image': Uint8List.fromList([1]),
                'frontApp': 'Maps',
              }
            : true;
      });
      await assistant.openSheet();

      await assistant.requestScreenAccess();
      final picture = await assistant.capture();

      expect(displays, ['laptop']);
      expect(picture.app, 'Maps');
      expect(picture.image, [1]);
      expect(windows.opened.single.isClosed, isFalse);
    });

    test('should tell whether it may see the screen', () async {
      answerScreen((call) async => call.method == 'isAllowed');

      expect((await assistant.state()).screenAccess, isTrue);
    });

    test('should take no picture once the sheet is closed', () async {
      await assistant.openSheet();
      await assistant.close();

      await expectLater(
        assistant.capture(),
        throwsA(ScreenCaptureFailure.closed),
      );
    });

    test('should go on taking pictures after Pip was dismissed, until Hermes '
        'is done', () async {
      final pictured = <Object?>[];
      answerScreen((call) async {
        pictured.add((call.arguments as Map)['display']);
        return {
          'image': Uint8List.fromList([1]),
          'frontApp': null,
        };
      });
      displays.mouse = (display: 'monitor', point: (x: 9, y: 9));
      pip.turn(on: true);
      await assistant.render(_working);
      await assistant.dismiss();

      await assistant.capture();

      expect(pictured, ['monitor']);

      await assistant.render((
        mood: AssistantMood.resting,
        appearance: AppearanceMode.auto,
        reachesBottomEdge: false,
        title: null,
        keepsBubble: true,
        seat: null,
        live: null,
        isChatOn: false,
        approval: null,
      ));
      await expectLater(
        assistant.capture(),
        throwsA(ScreenCaptureFailure.closed),
      );
    });

    test('should keep a picture to itself if the sheet closes '
        'meanwhile', () async {
      answerScreen((_) async {
        await assistant.close();
        return {
          'image': Uint8List.fromList([1]),
          'frontApp': null,
        };
      });
      await assistant.openSheet();

      await expectLater(
        assistant.capture(),
        throwsA(ScreenCaptureFailure.closed),
      );
    });

    for (final (name, isLocked, isScreenOff) in [
      ('locked', true, false),
      ('off or saved', false, true),
    ]) {
      final state = (
        savesPower: false,
        reducesMotion: false,
        isLocked: isLocked,
        isScreenOff: isScreenOff,
      );

      test('should take no picture while the screen is $name', () async {
        final calls = <String>[];
        answerScreen((call) async {
          calls.add(call.method);
          return null;
        });
        await assistant.openSheet();
        computer.change(state);

        await expectLater(
          assistant.capture(),
          throwsA(ScreenCaptureFailure.closed),
        );
        expect(calls, isEmpty);
      });

      test('should keep a picture to itself if the screen is $name '
          'meanwhile', () async {
        answerScreen((_) async {
          computer.change(state);
          return {
            'image': Uint8List.fromList([1]),
            'frontApp': null,
          };
        });
        await assistant.openSheet();

        await expectLater(
          assistant.capture(),
          throwsA(ScreenCaptureFailure.closed),
        );
      });
    }

    test('should show a message unless nobody can see it', () async {
      await assistant.showMessage('Live hung up after 2 quiet minutes');
      expect(windows.opened.single.isShown, isTrue);

      computer.change((
        savesPower: false,
        reducesMotion: false,
        isLocked: true,
        isScreenOff: false,
      ));
      await expectLater(
        assistant.showMessage('Live hung up after 3 quiet minutes'),
        throwsA(AssistantFailure.failed),
      );
      expect(windows.opened, hasLength(1));
    });

    test('should say that the user does not allow pictures', () async {
      answerScreen((_) => throw PlatformException(code: 'denied'));
      await assistant.openSheet();

      await expectLater(
        assistant.capture(),
        throwsA(ScreenCaptureFailure.denied),
      );
    });

    test('should not ask for the microphone to tell its state', () async {
      expect((await assistant.state()).microphone, isFalse);
      expect(system.questions, 0);
    });

    for (final (answer, permission) in [
      (true, MicrophonePermission.granted),
      (false, MicrophonePermission.blocked),
    ]) {
      test('should be $permission after the answer $answer', () async {
        system.answer = answer;

        expect(await assistant.requestMicrophone(), permission);
        expect((await assistant.state()).microphone, answer);
      });
    }

    test('should tell that the microphone could not be asked for', () async {
      system.failure = PlatformException(code: 'record');

      await expectLater(
        assistant.requestMicrophone(),
        throwsA(AssistantFailure.failed),
      );
    });

    test("should open the system's page for the microphone", () async {
      await assistant.openMicrophoneSettings();

      expect(opened, [macMicrophoneSettings]);
    });

    test('should close the sheet once a link has opened', () async {
      await assistant.openSheet();
      opens = false;
      expect(await assistant.openLink(Uri.https('example.com')), isFalse);
      expect(windows.opened.single.isClosed, isFalse);

      opens = true;
      expect(await assistant.openLink(Uri.https('example.com')), isTrue);
      expect(windows.opened.single.isClosed, isTrue);
    });

    test("should open the system's page for seeing the screen", () async {
      await assistant.openScreenSettings();

      expect(opened, [macScreenSettings]);
    });

    test('should tell that the settings did not open', () async {
      opens = false;

      await expectLater(
        assistant.openMicrophoneSettings(),
        throwsA(AssistantFailure.failed),
      );
    });
  });
}
