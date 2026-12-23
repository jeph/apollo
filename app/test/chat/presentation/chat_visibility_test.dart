import 'package:apollo/chat/presentation/chat_visibility.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChatVisibility screen access', () {
    late List<({String? reading, String? screen})> sent;
    late ChatVisibility visibility;

    setUp(() async {
      sent = [];
      visibility = ChatVisibility(
        ({
          required conversationId,
          required previews,
          required screenConversationId,
        }) => sent.add((reading: conversationId, screen: screenConversationId)),
      )..primary('main', foreground: true);
      await pumpEventQueue();
      sent.clear();
    });

    test('should offer the screen of the open assistant chat', () async {
      visibility.assistant('trip', open: true, screen: 'trip');
      await pumpEventQueue();

      expect(sent, [(reading: 'trip', screen: 'trip')]);
    });

    test('should keep the screen private unless it is offered', () async {
      visibility.assistant('trip', open: true);
      await pumpEventQueue();

      expect(sent, [(reading: 'trip', screen: null)]);
    });

    test('should offer the screen without claiming that the user reads the '
        'floating chat', () async {
      visibility
        ..primary('main', foreground: false)
        ..assistant(null, open: false, screen: 'trip');
      await pumpEventQueue();

      expect(sent, [(reading: null, screen: 'trip')]);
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
          (reading: null, screen: 'trip'),
          (reading: 'main', screen: null),
          (reading: null, screen: 'trip'),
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
        (reading: null, screen: 'trip'),
        (reading: 'trip', screen: 'trip'),
        (reading: null, screen: 'trip'),
      ]);
    });

    test('should withdraw the screen when it is no longer offered', () async {
      visibility.assistant('trip', open: true, screen: 'trip');
      await pumpEventQueue();
      visibility.assistant('trip', open: true);
      await pumpEventQueue();

      expect(sent, [
        (reading: 'trip', screen: 'trip'),
        (reading: 'trip', screen: null),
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
        (reading: 'trip', screen: null),
        (reading: 'ferry', screen: null),
      ]);
    });
  });
}
