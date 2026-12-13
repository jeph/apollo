typedef PushRead = ({String pairing, String conversationId, int throughId});
typedef PushTap = ({String pairing, String destination});
typedef PushChallenge = ({String requestId, String challenge, String binding});

abstract interface class PushMessaging {
  bool get autoInitEnabled;
  Stream<String> get registered;
  Stream<String> get unregistered;
  Stream<PushChallenge> get challenges;
  Stream<PushTap> get opened;
  Stream<PushRead> get reads;
  Future<void> dismissRead(String pairing, Map<String, int> reads);
  Future<PushTap?> initialDestination();
  Future<bool> requestPermission();
  Future<bool> isEnabled();
  Future<String> installationId();
  Future<void> register();
  Future<void> disable();
  Future<void> clearNotifications();
}

final class MessagingUnavailable implements Exception {
  const new();
}
