import 'package:apollo/home/domain/app_info.dart';
import 'package:apollo/home/domain/app_info_repository.dart';

final class StaticAppInfoRepository implements AppInfoRepository {
  const StaticAppInfoRepository({required this.appInfo});

  final AppInfo appInfo;

  @override
  AppInfo load() => appInfo;
}
