import 'package:apollo/live/domain/screen_reader.dart';
import 'package:apollo/live/domain/screen_share.dart';
import 'package:meta/meta.dart';

/// What a call needs to share the screen.
typedef LiveScreen = ({ScreenShare share, ScreenReader reader});

/// Why sharing couldn't start or didn't go on.
enum SharingProblem {
  notSignedIn,
  usedUp,
  unavailable,

  /// Taking one for the chat ends every other capture of the screen.
  screenshot,
}

/// Whether the user shares their screen in a call.
@immutable
sealed class const ScreenSharing();

final class const NotSharing({
  /// Null when the user said no or ended it.
  final SharingProblem? problem,
}) extends ScreenSharing {
  @override
  bool operator ==(Object other) =>
      other is NotSharing && problem == other.problem;

  @override
  int get hashCode => problem.hashCode;

  @override
  String toString() => 'NotSharing(${problem?.name})';
}

/// Android's question is on the screen.
final class const AskingToShare() extends ScreenSharing;

final class const Sharing({
  /// Why there is nothing to see at the moment.
  final ScreenObstacle? obstacle,
}) extends ScreenSharing {
  @override
  bool operator ==(Object other) =>
      other is Sharing && obstacle == other.obstacle;

  @override
  int get hashCode => obstacle.hashCode;

  @override
  String toString() => 'Sharing(${obstacle?.name})';
}
