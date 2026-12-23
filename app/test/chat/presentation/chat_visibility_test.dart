import 'package:apollo/chat/presentation/chat_visibility.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChatVisibility screen access', () {
    late List<({String? conversationId, bool canShowScreen})> sent;
    late ChatVisibility visibility;

    setUp(() async {
      sent = [];
      visibility = ChatVisibility(
        ({
          required conversationId,
          required previews,
          required canShowScreen,
        }) => sent.add((
          conversationId: conversationId,
          canShowScreen: canShowScreen,
        )),
      )..primary('main', foreground: true);
      await pumpEventQueue();
      sent.clear();
    });

    test('should offer the screen of the open overlay chat', () async {
      visibility.overlay('trip', expanded: true, canShowScreen: true);
      await pumpEventQueue();

      expect(sent, [(conversationId: 'trip', canShowScreen: true)]);
    });

    test('should keep the screen private unless it is offered', () async {
      visibility.overlay('trip', expanded: true);
      await pumpEventQueue();

      expect(sent, [(conversationId: 'trip', canShowScreen: false)]);
    });

    test('should withdraw the screen when the overlay closes', () async {
      visibility.overlay('trip', expanded: true, canShowScreen: true);
      await pumpEventQueue();
      visibility.overlay('trip', expanded: false, canShowScreen: true);
      await pumpEventQueue();

      expect(sent, [
        (conversationId: 'trip', canShowScreen: true),
        (conversationId: 'main', canShowScreen: false),
      ]);
    });

    test('should withdraw the screen when the chat changes', () async {
      visibility.overlay('trip', expanded: true, canShowScreen: true);
      await pumpEventQueue();
      visibility.overlay('train', expanded: true);
      await pumpEventQueue();

      expect(sent, [
        (conversationId: 'trip', canShowScreen: true),
        (conversationId: 'train', canShowScreen: false),
      ]);
    });

    test('should withdraw the screen when the setting turns off', () async {
      visibility.overlay('trip', expanded: true, canShowScreen: true);
      await pumpEventQueue();
      visibility.overlay('trip', expanded: true);
      await pumpEventQueue();

      expect(sent, [
        (conversationId: 'trip', canShowScreen: true),
        (conversationId: 'trip', canShowScreen: false),
      ]);
    });

    test('should withdraw the screen when Apollo is hidden', () async {
      visibility.overlay('trip', expanded: true, canShowScreen: true);
      await pumpEventQueue();
      visibility.primary('main', foreground: false);
      await pumpEventQueue();

      expect(sent, [
        (conversationId: 'trip', canShowScreen: true),
        (conversationId: null, canShowScreen: false),
      ]);
    });

    test('should not offer the screen before a chat exists', () async {
      visibility.overlay(null, expanded: true, canShowScreen: true);
      await pumpEventQueue();

      expect(sent.where((update) => update.canShowScreen), isEmpty);
    });
  });
}
