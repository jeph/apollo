import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/chat/data/shared_content_receiver.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/chat_shell.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/appearance_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';
import '../../support/pairing_fakes.dart';

void main() {
  group('Share composer', () {
    const channel = MethodChannel('apollo/share');
    final input = find.byKey(const ValueKey('chat-composer-input'));
    late TestChatStack stack;
    setUp(usePhoneSize);
    setUp(() async {
      stack = await TestChatStack.open();
    });
    tearDown(() => stack.dispose());
    Future<void> launch(WidgetTester tester) async {
      final appearance = AppearanceController(
        repository: MemoryAppearanceRepository(),
      );
      addTearDown(appearance.dispose);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async => null,
      );
      final receiver = MethodChannelSharedContentReceiver(
        channel,
        publishDestinations: false,
      );
      addTearDown(receiver.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.dark(),
          home: ChatShell(
            appearanceController: appearance,
            chatController: stack.controller,
            gateway: buildTestPairedGateway(),
            onCheckConnection: () {},
            onPairDifferentGateway: () {},
            onUnpair: () {},
            sharedContentReceiver: receiver,
          ),
        ),
      );
      await settleLiveStreams(tester);
    }

    Future<void> share(WidgetTester tester, String text) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
          MethodCall('shared', {'text': text, 'files': const <Object>[]}),
        ),
        null,
      );
      await settleLiveStreams(tester);
    }

    testWidgets('should send the question and shared selection only on tap', (
      tester,
    ) async {
      await launch(tester);
      await share(tester, 'São João');
      expect(stack.gatewayClient.sentMessages, isEmpty);
      await tester.enterText(input, 'Where?');
      await tester.tap(find.byTooltip('Send message'));
      await settleLiveStreams(tester);
      expect(
        stack.gatewayClient.sentMessages.single.text,
        'Where?\n\nSão João',
      );
      expect(find.text('To'), findsNothing);
    });

    testWidgets('should show shared text that arrives over the open list', (
      tester,
    ) async {
      await launch(tester);
      stack.controller
        ..openInbox()
        ..startNewConversation();
      await settleLiveStreams(tester);
      await tester.tap(find.byTooltip('Conversations'));
      await settleLiveStreams(tester);

      await share(tester, 'São João');

      expect(find.byType(ConversationsScreen), findsNothing);
      expect(find.text('Selected text'), findsOneWidget);
      expect(stack.controller.page.share?.text, 'São João');
    });

    testWidgets('should leave a typed draft alone on an empty share', (
      tester,
    ) async {
      await launch(tester);
      await tester.enterText(input, 'Keep me');
      await share(tester, '  \n');
      expect(stack.controller.page.draft, 'Keep me');
      expect(find.text('To'), findsNothing);
    });

    testWidgets('should keep the question after removing a short selection', (
      tester,
    ) async {
      await launch(tester);
      await share(tester, 'x');
      expect(find.text('Selected text'), findsOneWidget);
      await tester.enterText(input, 'Why?');
      await tester.tap(find.byTooltip('Remove shared text'));
      await tester.pumpAndSettle();
      expect(find.text('Selected text'), findsNothing);
      expect(find.text('To'), findsNothing);
      expect(stack.controller.page.draft, 'Why?');
    });
    testWidgets(
      'should move long text and its question without moving other drafts',
      (tester) async {
        await launch(tester);
        final now = stack.controller.now();
        await tester.runAsync(
          () => stack.conversations.upsert(
            Conversation(
              id: 'lisbon',
              title: 'Lisbon in March',
              createdAt: now,
              updatedAt: now,
            ),
          ),
        );
        await settleLiveStreams(tester);
        stack.controller.openConversation('lisbon');
        await settleLiveStreams(tester);
        await tester.enterText(input, 'Prior');
        final selection = '漢字\nSão' * 15000;
        await share(tester, selection);
        expect(find.text(selection), findsNothing);
        await tester.tap(find.text('Selected text'));
        await tester.pumpAndSettle();
        expect(find.byType(SelectableText), findsWidgets);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        await tester.enterText(input, 'Why?');
        await tester.tap(find.text('To'));
        await tester.pumpAndSettle();
        final search = find.widgetWithText(TextField, 'Search conversations');
        await tester.enterText(search, 'unmatched');
        await tester.pumpAndSettle();
        expect(find.text('No conversations found'), findsOneWidget);
        await tester.enterText(search, 'LISb');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lisbon in March').last);
        await settleLiveStreams(tester);
        expect(stack.controller.page.draft, 'Prior\nWhy?');
        expect(stack.controller.page.share?.text, selection);
        await tester.tap(find.text('To'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('New chat').last);
        await settleLiveStreams(tester);
        expect(stack.controller.page.draft, 'Why?');
        expect(stack.controller.page.share?.text, selection);
        expect(stack.controller.drafts['lisbon']?.draft, 'Prior');
      },
    );
    testWidgets(
      'should show a long link at narrow width with the keyboard open',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        tester.view.viewInsets = const FakeViewPadding(bottom: 248);
        await launch(tester);
        await share(tester, 'https://example.org/?q=${'a' * 10000}');
        expect(find.text('Shared link'), findsOneWidget);
        await tester.tap(find.text('To'));
        await tester.pumpAndSettle();
        expect(find.text('Search conversations'), findsOneWidget);
        await tester.tap(find.byTooltip('Close picker'));
        await tester.pumpAndSettle();
        expect(find.text('Shared link'), findsOneWidget);
      },
    );
  });
}
