import 'package:apollo/assistant/data/desktop_assistant.dart';
import 'package:apollo/assistant/data/desktop_sheet.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/live/data/desktop_microphone.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../live/data/fake_audio_recorder.dart';
import '../../support/desktop_fakes.dart';

void main() {
  group('DesktopAssistant', () {
    late FakeRecorderSystem system;
    late List<Uri> opened;
    late bool opens;
    late FakeFloatingWindows windows;
    late DesktopAssistant assistant;

    setUp(() {
      system = FakeRecorderSystem();
      opened = [];
      opens = true;
      assistant = DesktopAssistant(
        macSystem,
        sheet: DesktopSheet(
          windows: windows = FakeFloatingWindows(),
          displays: FakeDisplays(),
        ),
        microphone: DesktopMicrophone(system.createRecorder),
        microphoneSettings: macMicrophoneSettings,
        openApp: () async {},
        screenSettings: macScreenSettings,
        launch: (uri) async {
          opened.add(uri);
          return opens;
        },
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
