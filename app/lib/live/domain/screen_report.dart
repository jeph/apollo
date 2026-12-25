import 'package:apollo/live/domain/screen_share.dart';
import 'package:meta/meta.dart';

/// What the voice has to know about the user's screen. The newest one replaces
/// all earlier ones.
@immutable
sealed class ScreenReport {
  const new();
}

final class ScreenShared extends ScreenReport {
  const new();
}

/// The user said no to Android's question.
final class ScreenNotShared extends ScreenReport {
  const new();
}

/// Another report follows once the screen is still.
final class ScreenMovedOn extends ScreenReport {
  const new();
}

final class ScreenDescribed extends ScreenReport {
  const new(this.text);

  final String text;

  @override
  bool operator ==(Object other) =>
      other is ScreenDescribed && text == other.text;

  @override
  int get hashCode => text.hashCode;

  @override
  String toString() => 'ScreenDescribed($text)';
}

final class ScreenOutOfSight extends ScreenReport {
  const new(this.obstacle);

  final ScreenObstacle obstacle;

  @override
  bool operator ==(Object other) =>
      other is ScreenOutOfSight && obstacle == other.obstacle;

  @override
  int get hashCode => obstacle.hashCode;

  @override
  String toString() => 'ScreenOutOfSight(${obstacle.name})';
}

final class ScreenNoLongerShared extends ScreenReport {
  const new();
}
