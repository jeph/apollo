import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/appearance/domain/appearance_preference_repository.dart';
import 'package:flutter/foundation.dart';

final class AppearanceController extends ChangeNotifier {
  new({
    required this._repository,
    AppearanceMode initialMode = defaultAppearanceMode,
  }) : _mode = initialMode;

  final AppearancePreferenceRepository _repository;
  AppearanceMode _mode;

  AppearanceMode get mode => _mode;

  Future<void> load() async {
    final loaded = await _repository.load();
    if (loaded == _mode) {
      return;
    }
    _mode = loaded;
    notifyListeners();
  }

  Future<void> setMode(AppearanceMode nextMode) async {
    if (nextMode == _mode) {
      return;
    }
    _mode = nextMode;
    notifyListeners();
    await _repository.save(nextMode);
  }
}
