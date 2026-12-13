import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/chat_widget_helpers.dart';

void main() {
  group('Conversation history', () {
    setUp(usePhoneSize);
    testWidgets('should restore suggestions and selection after a turn', (
      tester,
    ) async {
      final working = ValueNotifier(true);
      addTearDown(working.dispose);
      final commands = [
        SlashCommand(name: 'model', description: 'Change model'),
      ];
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.dark(),
          home: ValueListenableBuilder(
            valueListenable: working,
            builder: (context, active, _) => ConversationScreen(
              conversation: null,
              timeline: const [],
              slashCommands: commands,
              isWorking: active,
              onOpenMenu: () {},
              onStartNewConversation: () {},
              onSubmitMessage: (_, {required attachments}) async => true,
            ),
          ),
        ),
      );
      final field = find.byType(TextField);
      await tester.showKeyboard(field);
      const draft = TextEditingValue(
        text: '/mod',
        selection: TextSelection(baseOffset: 1, extentOffset: 3),
      );
      tester.testTextInput.updateEditingValue(draft);
      await tester.pump();
      expect(find.text('/model'), findsNothing);
      working.value = false;
      await tester.pump();
      expect(find.text('/model'), findsOneWidget);
      expect(tester.widget<TextField>(field).controller!.value, draft);
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    });
    testWidgets(
      'should keep the reading position and draft while a reply grows',
      (tester) async {
        final time = DateTime(2026, 12, 12);
        final timeline = [
          for (var id = 1; id <= 60; id++)
            PersistedMessageEntry(
              ChatMessage(
                localId: id,
                conversationId: 'history',
                role: ChatMessageRole.user,
                content: 'Question $id',
                createdAt: time,
              ),
            ),
        ];
        final stream = ValueNotifier('First');
        addTearDown(stream.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: ApolloTheme.dark(),
            home: ConversationScreen(
              conversation: Conversation(
                id: 'history',
                createdAt: time,
                updatedAt: time,
              ),
              timeline: timeline,
              streamingText: stream,
              isWorking: true,
              onOpenMenu: () {},
              onStartNewConversation: () {},
              onSubmitMessage: (_, {required attachments}) async => true,
            ),
          ),
        );
        await tester.pump();
        final field = find.byType(TextField);
        await tester.enterText(field, 'another question');
        await tester.pump();
        await tester.drag(find.byType(CustomScrollView), const Offset(0, 240));
        await tester.pumpAndSettle();
        final anchor = find.text('Question 52').first;
        final before = tester.getTopLeft(anchor);
        stream.value = 'First\n\nSecond\n\nThird';
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(anchor), before);
        final jump = find.byTooltip('Jump to bottom');
        await tester.tap(jump);
        await tester.pumpAndSettle();
        expect(jump, findsNothing);
        expect(
          find.text('Third', findRichText: true).hitTestable(),
          findsWidgets,
        );
        expect(
          tester.widget<TextField>(field).controller!.text,
          'another question',
        );
        expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      },
    );
  });
}
