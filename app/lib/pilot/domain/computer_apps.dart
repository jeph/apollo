import 'package:apollo/shared/value_equality.dart';

/// The first of its [names] is the one the user sees, in the system's
/// language. The others also mean this app, such as its English name. [id] is
/// the system's own.
final class const ComputerApp({
  required final String id,
  required final List<String> names,
  final bool isApollo = false,
}) with ValueEquality {
  @override
  List<Object?> get fields => [id, names, isApollo];
}

enum AppsFailure implements Exception {
  /// The app is gone, or no app opens such a link.
  notFound,
  failed,
}

/// Throws an [AppsFailure].
abstract interface class ComputerApps() {
  Future<List<ComputerApp>> installed();

  /// Starts the app, or brings it to the front. Never opens Apollo.
  Future<void> open(ComputerApp app);

  /// Opens a link that is known to be safe, of any kind that Android opens.
  Future<void> openLink(String link);
}
