import 'package:apollo/desktop/domain/display.dart';

/// What Skydive wants to do and where. It does so after that time, unless the
/// user declines.
typedef PilotQuestion = ({String what, DisplayPlace place, Duration time});

/// What Pilot shows over other apps.
abstract interface class PilotScreen() {
  /// Whether Skydive may do it.
  Future<bool> confirm(PilotQuestion question);

  /// Takes the question away, which then counts as declined.
  void cancelConfirm();

  /// Skydive is about to change something on the screen.
  void castMagic();
}
