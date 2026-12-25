import 'package:apollo/chat/presentation/chat_visibility.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChatVisibility screen access', () {
    late List<({String? reading, String? screen, bool control})> sent;
    late ChatVisibility visibility;

    setUp(() async {
      sent = [];
      visibility = ChatVisibility(
        ({
          required conversationId,
          required previews,
          required screenConversationId,
          required canControlPhone,
          required tellingConversationId,
        }) => sent.add((
          reading: conversationId,
          screen: screenConversationId,
          control: canControlPhone,
        )),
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
        canControlPhone: true,
      );
      await pumpEventQueue();
      visibility.assistant('trip', open: true, canControlPhone: true);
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
}
