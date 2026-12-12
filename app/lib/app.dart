import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/config/domain/app_config.dart';
import 'package:apollo/home/domain/app_info_repository.dart';
import 'package:apollo/home/presentation/home_page.dart';
import 'package:material_ui/material_ui.dart';

class ApolloApp extends StatelessWidget {
  const new({
    required this.config,
    required this.appInfoRepository,
    required this.appearanceController,
    super.key,
  });

  final AppConfig config;
  final AppInfoRepository appInfoRepository;
  final AppearanceController appearanceController;

  @override
  Widget build(BuildContext context) {
    final appInfo = appInfoRepository.load();
    return ListenableBuilder(
      listenable: appearanceController,
      builder: (context, _) {
        return MaterialApp(
          title: appInfo.title,
          debugShowCheckedModeBanner: config.showDebugBanner,
          theme: ApolloTheme.light(),
          darkTheme: ApolloTheme.dark(),
          themeMode: toFlutterThemeMode(appearanceController.mode),
          home: HomePage(
            appInfo: appInfo,
            appearanceController: appearanceController,
          ),
        );
      },
    );
  }
}
