import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:apollo/desktop/domain/app_window.dart';
import 'package:apollo/desktop/presentation/window_state.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/inbox/presentation/inbox_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/chat_fakes.dart';
import '../../support/chat_widget_helpers.dart';

final _now = DateTime(2026, 12, 12, 15);

InboxCard _card(
  int id, {
  String? title,
  String content = 'Check the backup',
  DateTime? createdAt,
  String? conversationId,
  bool isRead = false,
}) => InboxCard(
  cardId: id,
  title: title,
  content: content,
  createdAt: createdAt ?? _now,
  isRead: isRead,
  conversationId: conversationId,
);

Widget _inbox(
  List<InboxCard> cards, {
  ValueChanged<int>? onRead,
  ValueChanged<InboxCard>? onOpenCard,
}) => InboxScreen(
  cards: cards,
  now: _now,
  onOpenMenu: () {},
  onStartNewConversation: () {},
  onOpenCard: onOpenCard ?? (_) {},
  onRead: onRead ?? (_) {},
);

Widget _app(Widget home) =>
    MaterialApp(theme: ApolloTheme.dark(), builder: withDraftScope, home: home);

void main() {
  group('InboxScreen', () {
    setUp(() {
      TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      );
    });

    testWidgets('should read the messages once their window has the focus', (
      tester,
    ) async {
      final window = ValueNotifier<AppWindowState?>((
        isVisible: true,
        hasFocus: false,
      ));
      addTearDown(window.dispose);
      final read = <int>[];
      await tester.pumpWidget(
        WindowStateScope(
          state: window,
          child: _app(_inbox([_card(2)], onRead: read.add)),
        ),
      );
      await tester.pumpAndSettle();
      expect(read, isEmpty);

      window.value = (isVisible: true, hasFocus: true);
      await tester.pumpAndSettle();
      expect(read, [2]);
    });

    testWidgets(
      'should group local days and open each card by its own action',
      (tester) async {
        final first = _card(
          2,
          createdAt: DateTime(2026, 12, 11, 23, 55),
          content: 'Review **the backup**',
        );
        final last = _card(7, title: 'Lease', conversationId: 'lease-thread');
        final opened = <InboxCard>[];
        await tester.pumpWidget(
          _app(_inbox([first, last], onOpenCard: opened.add)),
        );

        expect(find.byType(TextField), findsNothing);
        expect(find.text('Hermes'), findsOneWidget);
        expect(find.text('11:55 PM'), findsOneWidget);
        expect(
          find.text('Review the backup', findRichText: true),
          findsWidgets,
        );
        expect(
          tester.getTopLeft(find.text('Yesterday')).dy,
          lessThan(tester.getTopLeft(find.text('Today')).dy),
        );
        await tester.tap(find.text('Reply'));
        await tester.tap(find.text('Continue thread'));
        expect(opened, [first, last]);
      },
    );

    testWidgets(
      'should read through a replied card once and include new arrivals',
      (tester) async {
        final cards = [
          _card(3),
          _card(6, isRead: true, conversationId: 'thread'),
        ];
        final seen = <int>[];
        await tester.pumpWidget(_app(_inbox(cards, onRead: seen.add)));
        await tester.pumpWidget(_app(_inbox([...cards], onRead: seen.add)));
        await tester.pumpWidget(
          _app(_inbox([...cards, _card(11)], onRead: seen.add)),
        );
        expect(seen, [6, 11]);
        expect(find.text('Today'), findsOneWidget);
      },
    );

    testWidgets('should read through the highest visible ID even when an '
        'older message arrived late', (tester) async {
      final seen = <int>[];
      final cards = [
        _card(3, createdAt: DateTime(2026, 12, 12, 0, 18)),
        _card(1, createdAt: DateTime(2026, 12, 12, 2, 5)),
        _card(2, createdAt: DateTime(2026, 12, 12, 8, 30)),
      ];
      await tester.pumpWidget(_app(_inbox(cards, onRead: seen.add)));
      await tester.pumpWidget(_app(_inbox([...cards], onRead: seen.add)));

      expect(seen, [3]);
    });

    testWidgets(
      'should defer reading an arrival until the covering route closes',
      (tester) async {
        final seen = <int>[];
        final cards = ValueNotifier<List<InboxCard>>([]);
        addTearDown(cards.dispose);
        await tester.pumpWidget(
          _app(
            ValueListenableBuilder(
              valueListenable: cards,
              builder: (_, value, _) => _inbox(value, onRead: seen.add),
            ),
          ),
        );
        final context = tester.element(find.byType(InboxScreen));
        showDialog<void>(
          context: context,
          builder: (_) => const AlertDialog(title: Text('Settings')),
        );
        await tester.pumpAndSettle();
        cards.value = [_card(4)];
        await tester.pump();
        expect(seen, isEmpty);

        Navigator.of(tester.element(find.text('Settings'))).pop();
        await tester.pumpAndSettle();
        expect(seen, [4]);
      },
    );

    testWidgets('should wait for the app to resume before marking cards read', (
      tester,
    ) async {
      final seen = <int>[];
      final binding = tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      try {
        await tester.pumpWidget(_app(_inbox([_card(31)], onRead: seen.add)));
        expect(seen, isEmpty);
      } finally {
        binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }
      await tester.pump();
      expect(seen, [31]);
    });

    testWidgets(
      'should start at the newest card and only read visible arrivals',
      (tester) async {
        final seen = <int>[];
        final cards = List.generate(
          30,
          (i) => _card(i + 1, title: 'Report $i'),
        );
        await tester.pumpWidget(_app(_inbox(cards, onRead: seen.add)));
        expect(find.text('Report 29').hitTestable(), findsOneWidget);
        final list = find.byKey(const ValueKey<String>('inbox-list'));
        await tester.drag(list, const Offset(0, 700));
        await tester.pumpAndSettle();
        await tester.pumpWidget(
          _app(_inbox([...cards, _card(31)], onRead: seen.add)),
        );
        expect(seen, [30]);
        await tester.drag(list, const Offset(0, -1200));
        await tester.pumpAndSettle();
        expect(seen, [30, 31]);
      },
    );

    testWidgets('should keep a long report actionable at large text sizes', (
      tester,
    ) async {
      final card = _card(15, title: '備份' * 60, content: 'Long report ' * 80);
      final opened = <InboxCard>[];
      await tester.pumpWidget(
        _app(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(2),
            ),
            child: Center(
              child: SizedBox(
                width: 320,
                child: _inbox([card], onOpenCard: opened.add),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Reply'));
      expect(opened, [card]);
    });
  });

  group('Inbox thread', () {
    testWidgets('should seed a draft without an action or chat history', (
      tester,
    ) async {
      await tester.pumpWidget(_app(_thread(_card(1, title: 'Backup check'))));
      expect(find.text('Backup check'), findsNWidgets(2));
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Write a reply'), findsOneWidget);
      expect(find.text('Reply'), findsNothing);
      expect(find.text('Continue thread'), findsNothing);
    });

    testWidgets(
      'should show one seed before the oldest page and honor renames',
      (tester) async {
        final card = _card(1, title: 'Backup check', conversationId: 'thread');
        final thread = Conversation(id: 'thread', updatedAt: _now);
        final timeline = [
          PersistedMessageEntry(
            ChatMessage(
              localId: 1,
              conversationId: 'thread',
              role: ChatMessageRole.user,
              content: 'What went wrong?',
              createdAt: _now,
            ),
          ),
        ];
        await tester.pumpWidget(
          _app(
            _thread(card, conversation: thread, timeline: timeline, more: true),
          ),
        );
        expect(find.text('Backup check'), findsOneWidget);
        expect(find.text('Today'), findsNothing);

        await tester.pumpWidget(
          _app(
            _thread(
              card,
              conversation: Conversation(
                id: 'thread',
                title: '[Replying to maintenance]',
                updatedAt: _now,
              ),
              timeline: timeline,
            ),
          ),
        );
        expect(find.text('[Replying to maintenance]'), findsOneWidget);
        expect(find.text('Today'), findsOneWidget);
        expect(find.text('Saturday Dec 12'), findsNothing);
        expect(find.text('Continue thread'), findsNothing);
        expect(
          tester.getTopLeft(find.text('Backup check')).dy,
          lessThan(
            tester
                .getTopLeft(
                  find.text('What went wrong?', findRichText: true).first,
                )
                .dy,
          ),
        );
      },
    );
  });

  group('Conversations Inbox row', () {
    const platforms = TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    });
    late TestChatStack stack;
    setUp(() async {
      stack = await TestChatStack.open(
        syncedInbox: [
          _card(1, isRead: true),
          _card(2, title: 'Lease', content: 'Call\nthe landlord'),
          _card(3, createdAt: _now.subtract(const Duration(hours: 1))),
        ],
      );
    });
    testWidgets('should show the latest preview and only count unread cards', (
      tester,
    ) async {
      await tester.runAsync(
        () => stack.controller.attachGateway(testGatewayTarget()),
      );
      var opened = false;
      await tester.pumpWidget(
        _app(
          ConversationsScreen(
            chatController: stack.controller,
            onOpenInbox: () => opened = true,
            onSelectConversation: (_, {messageId}) {},
            onStartNewConversation: () {},
            onOpenSettings: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Lease · Call the landlord'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      await tester.tap(find.text('Lease · Call the landlord'));
      expect(opened, isTrue);
    }, variant: platforms);
  });
}

Widget _thread(
  InboxCard card, {
  Conversation? conversation,
  List<ChatTimelineEntry> timeline = const [],
  bool more = false,
}) => ConversationScreen(
  conversation: conversation,
  timeline: timeline,
  canLoadOlderHistory: more,
  isWorking: false,
  now: _now,
  inboxCard: card,
  onOpenMenu: () {},
  onStartNewConversation: () {},
  onSubmitMessage: (_, {required attachments}) async => true,
);
