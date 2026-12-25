import 'package:apollo/live/domain/screen_share.dart';
import 'package:meta/meta.dart';

/// What the voice has to know about the user's screen. The newest one replaces
/// all earlier ones.
@immutable
sealed class const ScreenReport();

final class const ScreenShared() extends ScreenReport;

/// The user said no to Android's question.
final class const ScreenNotShared() extends ScreenReport;

/// Another report follows once the screen is still.
final class const ScreenMovedOn() extends ScreenReport;

final class const ScreenDescribed(final String text) extends ScreenReport {
  @override
  bool operator ==(Object other) =>
      other is ScreenDescribed && text == other.text;

  @override
  int get hashCode => text.hashCode;

  @override
  String toString() => 'ScreenDescribed($text)';
}

final class const ScreenOutOfSight(final ScreenObstacle obstacle)
    extends ScreenReport {
  @override
  bool operator ==(Object other) =>
      other is ScreenOutOfSight && obstacle == other.obstacle;

  @override
  int get hashCode => obstacle.hashCode;

  @override
  String toString() => 'ScreenOutOfSight(${obstacle.name})';
}

final class const ScreenNoLongerShared() extends ScreenReport;
