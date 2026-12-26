abstract class const NamedException(final String message) implements Exception {
  @override
  String toString() => '$runtimeType: $message';
}
