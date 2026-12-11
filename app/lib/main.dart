import 'package:apollo/app.dart';
import 'package:apollo/home/data/static_app_info_repository.dart';
import 'package:apollo/home/domain/app_info.dart';
import 'package:flutter/widgets.dart';

void main() {
  const repository = StaticAppInfoRepository(
    appInfo: AppInfo(title: 'Apollo', message: 'Hello, Apollo!'),
  );
  runApp(const ApolloApp(appInfoRepository: repository));
}
