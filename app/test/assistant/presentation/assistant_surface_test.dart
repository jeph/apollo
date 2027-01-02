import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_surface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/assistant_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/live_fakes.dart';

void main() {
  group('AssistantSurface', () {
    late TestChatStack stack;
    late AssistantController assistant;
    late AssistantSurface surface;
    final composer = find.byKey(const ValueKey('chat-composer-input'));

    String typed(WidgetTester tester) =>
        tester.widget<TextField>(composer).controller!.text;

    Future<void> open(WidgetTester tester) async {
      stack = await TestChatStack.open();
      final platform = FakeAssistantPlatform()..handsBubbleOver = false;
      assistant = await buildTestAssistant(stack, platform);
      addTearDown(() async {
        assistant.dispose();
        await pumpEventQueue();
      });
      await assistant.initialize();
      surface = AssistantSurface(
        assistant: assistant,
        primary: stack.controller,
      );
      await tester.pumpWidget(buildChatShell(stack));
      stack.controller.openConversation('trip');
      platform.emit(const AssistantOpened(resume: false));
      await settleLiveStreams(tester);
      assistant.openConversation('trip');
      await settleLiveStreams(tester);
    }

    final computers = TargetPlatformVariant.only(TargetPlatform.macOS);

    testWidgets('should take unsent text along to a chat that Apollo already '
        'shows', (tester) async {
      await open(tester);
      assistant.chat.page.draft = 'Which tram?';

      await surface.openApp();
      await settleLiveStreams(tester);

      expect(typed(tester), 'Which tram?');
      expect(assistant.chat.page.draft, isEmpty);
    }, variant: computers);

    testWidgets('should leave unsent text in the sheet when Apollo has some of '
        'its own', (tester) async {
      await open(tester);
      await tester.enterText(composer, 'Mine');
      assistant.chat.page.draft = 'Which tram?';

      await surface.openApp();
      await settleLiveStreams(tester);

      expect(typed(tester), 'Mine');
      expect(assistant.chat.page.draft, 'Which tram?');
    }, variant: computers);
  });
}
