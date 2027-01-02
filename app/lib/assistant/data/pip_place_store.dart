import 'package:apollo/shared/native/floating_dock.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where Pip waits, and on which display. Without one, it is the main display.
typedef PipPlace = ({String? display, DockPlace dock});

/// Where he waits until the user puts him somewhere else.
const PipPlace firstPipPlace = (
  display: null,
  dock: (rightEdge: true, verticalPosition: 0.7),
);

const _displayKey = 'pip.place.display';
const _rightEdgeKey = 'pip.place.rightEdge';
const _heightKey = 'pip.place.height';

final class const PipPlaceStore(final SharedPreferencesAsync _preferences) {
  Future<PipPlace> load() async => (
    display: await _preferences.getString(_displayKey),
    dock: (
      rightEdge:
          await _preferences.getBool(_rightEdgeKey) ??
          firstPipPlace.dock.rightEdge,
      verticalPosition:
          await _preferences.getDouble(_heightKey) ??
          firstPipPlace.dock.verticalPosition,
    ),
  );

  Future<void> save({required String display, required DockPlace dock}) async {
    await _preferences.setString(_displayKey, display);
    await _preferences.setBool(_rightEdgeKey, dock.rightEdge);
    await _preferences.setDouble(_heightKey, dock.verticalPosition);
  }
}
