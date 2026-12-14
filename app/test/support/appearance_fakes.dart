import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/appearance/domain/appearance_preference_repository.dart';

final class MemoryAppearanceRepository
    implements AppearancePreferenceRepository {
  new([this.storedMode = defaultAppearanceMode]);

  AppearanceMode storedMode;
  final List<AppearanceMode> savedModes = [];

  @override
  Future<AppearanceMode> load() async => storedMode;

  @override
  Future<void> save(AppearanceMode mode) async {
    storedMode = mode;
    savedModes.add(mode);
  }
}
