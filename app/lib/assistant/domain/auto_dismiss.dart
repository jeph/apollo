/// How long a chat may stay in the row without a look or a message.
const List<Duration> autoDismissTimes = [
  Duration(minutes: 5),
  Duration(minutes: 10),
  Duration(minutes: 15),
  Duration(minutes: 30),
  Duration(hours: 1),
  Duration(hours: 3),
  Duration(hours: 6),
  Duration(days: 1),
  Duration(days: 3),
  Duration(days: 7),
];

abstract interface class AutoDismissRepository() {
  /// Null while chats stay until the user takes them out.
  Future<Duration?> load();

  Future<void> save(Duration? after);
}
