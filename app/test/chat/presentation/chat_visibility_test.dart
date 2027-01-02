import 'package:apollo/chat/presentation/chat_visibility.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChatVisibility screen access', () {
    late List<({String? reading, String? screen, bool control})> sent;
    late ChatVisibility visibility;

    setUp(() async {
      sent = [];
      visibility = ChatVisibility(
        (visible) => sent.add((
          reading: visible.conversationIds.singleOrNull,
          screen: visible.screenConversationId,
          control: visible.canControlAndroid,
        )),
        hasWindows: false,
      )..primary('main', foreground: true);
      await pumpEventQueue();
      sent.clear();
    });

    test('should offer the screen of the open assistant chat', () async {
      visibility.assistant('trip', open: true, screen: 'trip');
      await pumpEventQueue();

      expect(sent, [(reading: 'trip', screen: 'trip', control: false)]);
    });

    test('should keep the screen private unless it is offered', () async {
      visibility.assistant('trip', open: true);
      await pumpEventQueue();

      expect(sent, [(reading: 'trip', screen: null, control: false)]);
    });

    test('should offer the screen without claiming that the user reads the '
        'floating chat', () async {
      visibility
        ..primary('main', foreground: false)
        ..assistant(null, open: false, screen: 'trip');
      await pumpEventQueue();

      expect(sent, [(reading: null, screen: 'trip', control: false)]);
    });

    test('should show the chat of a Live call while no other is', () async {
      visibility
        ..primary('main', foreground: false)
        ..assistant(null, open: false, live: 'trip');
      await pumpEventQueue();
      visibility.primary('main', foreground: true);
      await pumpEventQueue();

      expect(sent, [
        (reading: 'trip', screen: null, control: false),
        (reading: 'main', screen: null, control: false),
      ]);
    });

    test(
      'should withdraw the screen while Apollo itself is in front',
      () async {
        visibility
          ..primary('main', foreground: false)
          ..assistant(null, open: false, screen: 'trip');
        await pumpEventQueue();
        visibility.primary('main', foreground: true);
        await pumpEventQueue();
        visibility.primary('main', foreground: false);
        await pumpEventQueue();

        expect(sent, [
          (reading: null, screen: 'trip', control: false),
          (reading: 'main', screen: null, control: false),
          (reading: null, screen: 'trip', control: false),
        ]);
      },
    );

    test('should keep offering the screen while the sheet opens and closes '
        'over another app', () async {
      visibility
        ..primary('main', foreground: false)
        ..assistant(null, open: false, screen: 'trip');
      await pumpEventQueue();
      visibility.assistant('trip', open: true, screen: 'trip');
      await pumpEventQueue();
      visibility.primary('main', foreground: true);
      await pumpEventQueue();
      visibility.primary('main', foreground: false);
      await pumpEventQueue();
      visibility.assistant(null, open: false, screen: 'trip');
      await pumpEventQueue();

      expect(sent, [
        (reading: null, screen: 'trip', control: false),
        (reading: 'trip', screen: 'trip', control: false),
        (reading: null, screen: 'trip', control: false),
      ]);
    });

    test('should offer the screen beside a visible window of Apollo', () async {
      final screens = <String?>[];
      ChatVisibility(
          (visible) => screens.add(visible.screenConversationId),
          hasWindows: true,
        )
        ..primary('main', foreground: true)
        ..assistant(null, open: false, screen: 'trip');
      await pumpEventQueue();

      expect(screens, ['trip']);
    });

    test('should withdraw the screen when it is no longer offered', () async {
      visibility.assistant('trip', open: true, screen: 'trip');
      await pumpEventQueue();
      visibility.assistant('trip', open: true);
      await pumpEventQueue();

      expect(sent, [
        (reading: 'trip', screen: 'trip', control: false),
        (reading: 'trip', screen: null, control: false),
      ]);
    });

    test('should offer control only together with the screen', () async {
      visibility.assistant(
        'trip',
        open: true,
        screen: 'trip',
        canControlAndroid: true,
      );
      await pumpEventQueue();
      visibility.assistant('trip', open: true, canControlAndroid: true);
      await pumpEventQueue();

      expect(sent, [
        (reading: 'trip', screen: 'trip', control: true),
        (reading: 'trip', screen: null, control: false),
      ]);
    });

    test('should wait for the last answer before withdrawing the screen from '
        'behind Apollo', () async {
      visibility
        ..primary('main', foreground: false)
        ..assistant(null, open: false, screen: 'trip', isScreenInUse: true);
      await pumpEventQueue();
      visibility.primary('main', foreground: true);
      await pumpEventQueue();
      visibility.assistant(null, open: false, screen: 'trip');
      await pumpEventQueue();

      expect(sent, [
        (reading: null, screen: 'trip', control: false),
        (reading: 'main', screen: 'trip', control: false),
        (reading: 'main', screen: null, control: false),
      ]);
    });

    test('should show the assistant chat over an expanded bubble', () async {
      visibility
        ..overlay('train', expanded: true)
        ..assistant('trip', open: true);
      await pumpEventQueue();
      visibility.overlay('ferry', expanded: true);
      await pumpEventQueue();
      visibility.assistant('trip', open: false);
      await pumpEventQueue();

      expect(sent, [
        (reading: 'trip', screen: null, control: false),
        (reading: 'ferry', screen: null, control: false),
      ]);
    });
  });

  group('ChatVisibility of an app and an assistant with windows', () {
    late List<Set<String>> sent;
    late ChatVisibility visibility;

    setUp(() async {
      sent = [];
      visibility = ChatVisibility(
        (visible) => sent.add(visible.conversationIds),
        hasWindows: true,
      )..primary('main', foreground: true);
      await pumpEventQueue();
      sent.clear();
    });

    test('should name the chats of both while both are open', () async {
      visibility.assistant('trip', open: true);
      await pumpEventQueue();
      visibility.assistant(null, open: false);
      await pumpEventQueue();

      expect(sent, [
        {'main', 'trip'},
        {'main'},
      ]);
    });

    test('should say nothing new when both show the same chat', () async {
      visibility.assistant('main', open: true);
      await pumpEventQueue();

      expect(sent, isEmpty);
    });

    test('should also name the chat of a Live call', () async {
      visibility.assistant('trip', open: true, live: 'train');
      await pumpEventQueue();
      visibility.assistant(null, open: false, live: 'train');
      await pumpEventQueue();

      expect(sent, [
        {'main', 'trip', 'train'},
        {'main', 'train'},
      ]);
    });

    test('should name the chat of the assistant without the app', () async {
      visibility
        ..primary('main', foreground: false)
        ..assistant('trip', open: true);
      await pumpEventQueue();

      expect(sent, [
        {'trip'},
      ]);
    });

    test('should go on naming the chat of the app while the assistant shows '
        'its list', () async {
      visibility.assistant(null, open: true);
      await pumpEventQueue();

      expect(sent, isEmpty);
    });
  });
}
