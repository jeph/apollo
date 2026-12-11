import 'package:apollo/home/domain/app_info.dart';

abstract interface class AppInfoRepository {
  AppInfo load();
}
