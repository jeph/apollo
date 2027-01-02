import 'package:apollo/desktop/domain/display.dart';
import 'package:apollo/shared/value_equality.dart';

final class const ScreenLine(final String text, final DisplayArea area)
    with ValueEquality {
  @override
  List<Object?> get fields => [text, area];
}

/// The lines are in reading order. The app in front has the name that the user
/// sees.
typedef ScreenText = ({String? frontApp, List<ScreenLine> lines});

enum ScreenReaderFailure implements Exception {
  /// The user has to let Apollo see the screen first.
  notAllowed,
  failed,
}

abstract interface class ScreenReader() {
  /// Everything written on the display with that [Display.id], except in
  /// Apollo's own windows. Throws a [ScreenReaderFailure].
  Future<ScreenText> read(String display);
}
