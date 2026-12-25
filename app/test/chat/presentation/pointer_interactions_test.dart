import 'dart:ui' show PointerDeviceKind;

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/external_links.dart';
import 'package:apollo/chat/presentation/markdown/apollo_markdown_body.dart';
import 'package:apollo/chat/presentation/new_conversation_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/chat_widget_helpers.dart';

const _desktop = TargetPlatformVariant({
  TargetPlatform.macOS,
  TargetPlatform.windows,
});
final _now = DateTime(2026, 12, 12);

Future<void> _showReply(
  WidgetTester tester,
  String markdown, {
  required Future<bool> Function(Uri) launch,
}) async {
  await tester.pumpWidget(
    ExternalLinks(
      launch: launch,
      child: MaterialApp(
        theme: ApolloTheme.light(),
        builder: withDraftScope,
        home: ConversationScreen(
          conversation: null,
          timeline: [
            PersistedMessageEntry(
              ChatMessage(
                localId: 1,
                conversationId: 'links',
                role: ChatMessageRole.assistant,
                content: markdown,
                createdAt: _now,
              ),
            ),
          ],
          isWorking: false,
          onOpenMenu: () {},
          onStartNewConversation: () {},
          onSubmitMessage: (_, {required attachments}) async => true,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Offset _linkPosition(WidgetTester tester) =>
    tester.getTopLeft(find.byType(ApolloMarkdownBody)) + const Offset(8, 10);

void main() {
  group('Desktop pointer', () {
    testWidgets(
      'should scroll from the window edge while keeping the reply centered',
      (tester) async {
        tester.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(1200, 640);
        addTearDown(tester.view.reset);
        await _showReply(
          tester,
          'Long reply\n\n' * 50,
          launch: (_) async => true,
        );
        final reply = find.byType(ApolloMarkdownBody);
        final before = tester.getRect(reply);

        final mouse = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(
          mouse.addPointer(location: const Offset(1198, 320)),
        );
        await tester.sendEventToBinding(mouse.scroll(const Offset(0, -100)));
        await tester.sendEventToBinding(mouse.removePointer());
        await tester.pumpAndSettle();

        expect(before.center.dx, 600);
        expect(before.width, 680);
        expect(tester.getTopLeft(reply).dy, greaterThan(before.top));
      },
      variant: _desktop,
    );

    testWidgets(
      'should distinguish recent chats and buttons from labels and text fields',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: ApolloTheme.dark(),
            builder: withDraftScope,
            home: NewConversationScreen(
              now: _now,
              recentConversations: [
                Conversation(
                  id: 'recent',
                  title: 'Trip planning',
                  createdAt: _now,
                  updatedAt: _now,
                ),
              ],
              onOpenMenu: () {},
              onOpenConversation: (_) {},
              onSubmitMessage: (_, {required attachments}) async => true,
            ),
          ),
        );
        final mouse = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(mouse.addPointer());
        Future<MouseCursor?> cursorAt(Finder target) async {
          await tester.sendEventToBinding(
            mouse.hover(tester.getCenter(target)),
          );
          await tester.pumpAndSettle();
          return tester.binding.mouseTracker.debugDeviceActiveCursor(
            mouse.device,
          );
        }

        expect(
          await cursorAt(find.text('Trip planning')),
          SystemMouseCursors.click,
        );
        expect(
          await cursorAt(find.text('Pick up where you left off')),
          SystemMouseCursors.basic,
        );
        expect(
          await cursorAt(find.byTooltip('Attach photos or files')),
          SystemMouseCursors.click,
        );
        expect(await cursorAt(find.byType(TextField)), SystemMouseCursors.text);
        await tester.sendEventToBinding(mouse.removePointer());
      },
      variant: _desktop,
    );
  });

  group('Reply links', () {
    testWidgets(
      'should show a hand and open the complete destination once on click',
      (tester) async {
        final opened = <Uri>[];
        const url = 'https://example.org/caf%C3%A9?a=1&b=2#hours';
        await _showReply(
          tester,
          '[Hours]($url) for today',
          launch: (uri) async {
            opened.add(uri);
            return true;
          },
        );
        final position = _linkPosition(tester);
        final mouse = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(mouse.addPointer(location: position));
        expect(
          tester.binding.mouseTracker.debugDeviceActiveCursor(mouse.device),
          SystemMouseCursors.click,
        );
        await tester.sendEventToBinding(mouse.down(position));
        await tester.sendEventToBinding(mouse.up());
        await tester.sendEventToBinding(mouse.removePointer());
        await tester.pumpAndSettle();
        expect(opened, [Uri.parse(url)]);
      },
      variant: _desktop,
    );

    testWidgets(
      'should open a link in selectable text once on tap',
      (tester) async {
        final opened = <Uri>[];
        const url = 'https://example.org/caf%C3%A9?a=1&b=2#hours';
        await _showReply(
          tester,
          '[Hours]($url) for today',
          launch: (uri) async {
            opened.add(uri);
            return true;
          },
        );
        await tester.tapAt(_linkPosition(tester));
        await tester.pumpAndSettle();
        expect(opened, [Uri.parse(url)]);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.iOS,
      }),
    );

    for (final (kind, href) in const [
      ('a file URL', 'file:///tmp/example'),
      ('an absolute path', '/home/hermes/report%20final.pdf'),
      ('a home path', '~/notes/plan.md'),
      ('a relative path', 'src/app.py#L42'),
      ('a file with a line number', 'app.py:42'),
      ('a Windows path', r'C:\Users\hermes\report.pdf'),
    ]) {
      testWidgets(
        'should ask for the file instead of opening $kind on the host',
        (tester) async {
          await _showReply(
            tester,
            '[Report](<$href>)',
            launch: (uri) async => fail('Unexpected launch of $uri'),
          );
          await tester.tapAt(_linkPosition(tester));
          await tester.pumpAndSettle();
          expect(
            find.text(
              'This file is on the computer running Hermes. '
              'Ask Hermes to send it.',
            ),
            findsOneWidget,
          );
        },
      );
    }

    testWidgets('should refuse links with unsupported schemes', (tester) async {
      await _showReply(
        tester,
        '[Call](tel:+15550100)',
        launch: (uri) async => fail('Unexpected launch of $uri'),
      );
      await tester.tapAt(_linkPosition(tester));
      await tester.pumpAndSettle();
      expect(find.text('Could not open this link.'), findsOneWidget);
    });

    testWidgets('should tell the user if the system cannot open a link', (
      tester,
    ) async {
      await _showReply(
        tester,
        '[Help](https://example.org)',
        launch: (uri) async => throw PlatformException(code: 'unavailable'),
      );
      await tester.tapAt(_linkPosition(tester));
      await tester.pumpAndSettle();
      expect(find.text('Could not open this link.'), findsOneWidget);
    });
  });
}
