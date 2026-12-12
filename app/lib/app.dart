import 'package:apollo/home/domain/app_info_repository.dart';
import 'package:apollo/home/presentation/home_page.dart';
import 'package:material_ui/material_ui.dart';

class ApolloApp extends StatelessWidget {
  const new({required this.appInfoRepository, super.key});

  final AppInfoRepository appInfoRepository;

  @override
  Widget build(BuildContext context) {
    final appInfo = appInfoRepository.load();
    return MaterialApp(
      title: appInfo.title,
      home: HomePage(appInfo: appInfo),
    );
  }
}
