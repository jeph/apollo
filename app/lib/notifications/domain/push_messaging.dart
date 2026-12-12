abstract interface class PushMessaging {
  Stream<String?> get registrations;
  Stream<String> get opened;
  Future<String?> initialDestination();
  Future<bool> requestPermission();
  Future<bool> isEnabled();
  Future<void> register();
  Future<void> disable();
}

final class MessagingUnavailable implements Exception {
  const new();
}
