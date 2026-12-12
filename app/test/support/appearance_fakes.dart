import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/appearance/domain/appearance_preference_repository.dart';
import 'package:apollo/home/domain/app_info.dart';
import 'package:apollo/home/domain/app_info_repository.dart';

final class FakeAppInfoRepository implements AppInfoRepository {
  const new(this._appInfo);

  final AppInfo _appInfo;

  @override
  AppInfo load() => _appInfo;
}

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
