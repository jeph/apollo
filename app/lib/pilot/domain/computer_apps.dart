import 'package:apollo/shared/value_equality.dart';

/// [name] is the one the user sees, in the system's language. [id] is the
/// system's own.
final class const ComputerApp({
  required final String id,
  required final String name,
}) with ValueEquality {
  @override
  List<Object?> get fields => [id, name];
}

enum AppsFailure implements Exception {
  /// The app is gone, or no app opens such a link.
  notFound,
  failed,
}

/// Throws an [AppsFailure].
abstract interface class ComputerApps() {
  Future<List<ComputerApp>> installed();

  /// Starts the app, or brings it to the front.
  Future<void> open(ComputerApp app);

  Future<void> openLink(Uri link);
}
