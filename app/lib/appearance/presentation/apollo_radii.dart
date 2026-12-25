import 'package:material_ui/material_ui.dart';

abstract final class ApolloRadii() {
  static const double switchTrack = 14;
  static const double segment = 21;
  static const double card = 26;
  static const double dialog = 28;
  static const double button = 29;

  static const BorderRadius switchTrackBorder = BorderRadius.all(
    Radius.circular(switchTrack),
  );
  static const BorderRadius segmentBorder = BorderRadius.all(
    Radius.circular(segment),
  );
  static const BorderRadius cardBorder = BorderRadius.all(
    Radius.circular(card),
  );
  static const BorderRadius dialogBorder = BorderRadius.all(
    Radius.circular(dialog),
  );
  static const BorderRadius buttonBorder = BorderRadius.all(
    Radius.circular(button),
  );
}
